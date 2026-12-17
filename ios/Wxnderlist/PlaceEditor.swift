import MapKit
import SwiftUI
import WxCore

/// A to-do's reminder at a place: look the place up (or use where I am), the circle's size, arriving or
/// leaving. Saves as it's picked and stays open, like When; Remove takes it off. The server keeps it, so
/// the phones I use all know it.
struct PlaceEditor: View {
    @Environment(Session.self) var session
    @Environment(\.dismiss) var dismiss
    let taskID: String

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var nothingFound = false
    @StateObject private var here = WhereAmI()

    static let radii = [100, 150, 250, 500, 1000, 2000]

    var body: some View {
        let _ = session.version
        let swatch = session.swatch
        let place = (try? session.store.placeReminder(forTask: taskID)) ?? nil
        NavigationStack {
            List {
                if let place, let lat = place.latitude, let lon = place.longitude, let radius = place.radius {
                    Section {
                        let centre = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                        Map(initialPosition: .region(MKCoordinateRegion(center: centre, latitudinalMeters: Double(radius) * 5, longitudinalMeters: Double(radius) * 5)), interactionModes: []) {
                            Marker(place.placeName ?? "Place", coordinate: centre)
                            MapCircle(center: centre, radius: CLLocationDistance(radius)).foregroundStyle(swatch.control.opacity(0.25))
                        }
                        .id("\(lat),\(lon),\(radius)")
                        .frame(height: 170)
                        .listRowInsets(EdgeInsets())
                        Picker("Remind me", selection: Binding(get: { PlaceTrigger(rawValue: place.placeTrigger ?? "") ?? .arrive }, set: { save(place, trigger: $0) })) {
                            ForEach(PlaceTrigger.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Picker("Circle", selection: Binding(get: { radius }, set: { save(place, radius: $0) })) {
                            ForEach(Self.radii + (Self.radii.contains(radius) ? [] : [radius]), id: \.self) { Text(Self.length($0)).tag($0) }
                        }
                    } header: { Text(place.placeName ?? "Place") }
                    Section {
                        Button("Remove", role: .destructive) { session.perform { try await $0.clearPlaceReminder(task: taskID) }; dismiss() }
                    }
                }
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Address or place", text: $query).submitLabel(.search).onSubmit(search)
                            .textInputAutocapitalization(.words).autocorrectionDisabled()
                        if searching { ProgressView() }
                    }
                    Button { here.look() } label: { Label("Use my location", systemImage: "location") }
                    if here.denied {
                        Text("Location is off for Wxnderlist. Turn it on in Settings to remind you at places.").font(.footnote).foregroundStyle(.secondary)
                    } else if here.status == .authorizedWhenInUse {
                        Text("Allow “Always” for Wxnderlist in Settings, so places far away are picked up as you move, with the app closed.").font(.footnote).foregroundStyle(.secondary)
                    } else if here.failed {
                        Text("Couldn't find where you are.").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(results, id: \.self) { item in
                        Button { choose(item.placemark.coordinate, name: Self.name(item), existing: place) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.name(item))
                                if let line = Self.address(item) { Text(line).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    if nothingFound { Text("Nothing found.").font(.footnote).foregroundStyle(.secondary) }
                } header: { Text(place == nil ? "Remind me at a place" : "Change the place") }
                  footer: { Text("It reminds you on every phone of yours that has this on (Settings). iOS watches 20 places at a time, the nearest to you.") }
            }
            .navigationTitle("Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: here.found?.latitude) { _, _ in
                if let c = here.found { choose(c, name: "My location", existing: place); here.found = nil }
            }
        }
        .presentationDetents([.large])
    }

    static func length(_ metres: Int) -> String { metres >= 1000 ? "\(Double(metres) / 1000) km".replacingOccurrences(of: ".0 ", with: " ") : "\(metres) m" }

    static func name(_ item: MKMapItem) -> String { item.name ?? item.placemark.title ?? "Place" }

    static func address(_ item: MKMapItem) -> String? {
        let p = item.placemark
        let line = [p.thoroughfare.map { t in [t, p.subThoroughfare].compactMap { $0 }.joined(separator: " ") }, p.locality].compactMap { $0 }.joined(separator: ", ")
        return line.isEmpty ? nil : line
    }

    func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        nothingFound = false
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        MKLocalSearch(request: request).start { response, _ in
            Task { @MainActor in
                searching = false
                results = Array((response?.mapItems ?? []).prefix(8))
                nothingFound = results.isEmpty
            }
        }
    }

    /// A place picked: a new reminder (arriving, 150 m), or the same one moved.
    func choose(_ c: CLLocationCoordinate2D, name: String, existing: ReminderRecord?) {
        let radius = existing?.radius ?? PlaceLimits.defaultRadius
        let trigger = PlaceTrigger(rawValue: existing?.placeTrigger ?? "") ?? .arrive
        let id = taskID
        here.ask()
        session.perform { try await $0.setPlaceReminder(task: id, latitude: c.latitude, longitude: c.longitude, radius: radius, name: name, trigger: trigger) }
        results = []
        query = ""
    }

    func save(_ p: ReminderRecord, radius: Int? = nil, trigger: PlaceTrigger? = nil) {
        guard let lat = p.latitude, let lon = p.longitude else { return }
        let id = taskID, name = p.placeName
        let r = radius ?? p.radius ?? PlaceLimits.defaultRadius
        let t = trigger ?? PlaceTrigger(rawValue: p.placeTrigger ?? "") ?? .arrive
        session.perform { try await $0.setPlaceReminder(task: id, latitude: lat, longitude: lon, radius: r, name: name, trigger: t) }
    }
}
