import MapKit
import SwiftUI
import WxCore

/// Looking a place up: an address or name, or where I am. Used by the to-do's Where sheet and by the add
/// field's Place… (the place is then a chip until the to-do is added).
struct PlaceSearchSection: View {
    var header: String
    var onChoose: (CLLocationCoordinate2D, String) -> Void

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var nothingFound = false
    @StateObject private var here = WhereAmI()

    var body: some View {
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
                Button { picked(item.placemark.coordinate, PlaceFormat.name(item)) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PlaceFormat.name(item))
                        if let line = PlaceFormat.address(item) { Text(line).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            }
            if nothingFound { Text("Nothing found.").font(.footnote).foregroundStyle(.secondary) }
        } header: { Text(header) }
          footer: { Text("It reminds you on every phone of yours that has this on (Settings). iOS watches 20 places at a time, the nearest to you.") }
        .onChange(of: here.found?.latitude) { _, _ in
            if let c = here.found { picked(c, String(localized: "My location")); here.found = nil }
        }
    }

    func picked(_ c: CLLocationCoordinate2D, _ name: String) {
        here.ask()
        results = []
        query = ""
        onChoose(c, name)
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
}

enum PlaceFormat {
    static let radii = [100, 150, 250, 500, 1000, 2000]

    static func length(_ metres: Int) -> String { metres >= 1000 ? "\(Double(metres) / 1000) km".replacingOccurrences(of: ".0 ", with: " ") : "\(metres) m" }

    static func name(_ item: MKMapItem) -> String { item.name ?? item.placemark.title ?? String(localized: "Place") }

    static func address(_ item: MKMapItem) -> String? {
        let p = item.placemark
        let line = [p.thoroughfare.map { t in [t, p.subThoroughfare].compactMap { $0 }.joined(separator: " ") }, p.locality].compactMap { $0 }.joined(separator: ", ")
        return line.isEmpty ? nil : line
    }
}

/// The add field's Place…: look a place up; it comes back as a chip on the field.
struct PlacePicker: View {
    @Environment(\.dismiss) var dismiss
    var onPick: (PlaceChoice) -> Void

    var body: some View {
        NavigationStack {
            List {
                PlaceSearchSection(header: String(localized: "Remind me at a place")) { c, name in
                    onPick(PlaceChoice(latitude: c.latitude, longitude: c.longitude, name: name))
                    dismiss()
                }
            }
            .navigationTitle("Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

/// A to-do's reminder at a place: look the place up (or use where I am), the circle's size, arriving or
/// leaving. Saves as it's picked and stays open, like When; Remove takes it off. The server keeps it, so
/// the phones I use all know it.
struct PlaceEditor: View {
    @Environment(Session.self) var session
    @Environment(\.dismiss) var dismiss
    let taskID: String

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
                            Marker(place.placeName ?? String(localized: "Place"), coordinate: centre)
                            MapCircle(center: centre, radius: CLLocationDistance(radius)).foregroundStyle(swatch.control.opacity(0.25))
                        }
                        .id("\(lat),\(lon),\(radius)")
                        .frame(height: 170)
                        .listRowInsets(EdgeInsets())
                        Picker("Remind me", selection: Binding(get: { PlaceTrigger(rawValue: place.placeTrigger ?? "") ?? .arrive }, set: { save(place, trigger: $0) })) {
                            ForEach(PlaceTrigger.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Picker("Circle", selection: Binding(get: { radius }, set: { save(place, radius: $0) })) {
                            ForEach(PlaceFormat.radii + (PlaceFormat.radii.contains(radius) ? [] : [radius]), id: \.self) { Text(PlaceFormat.length($0)).tag($0) }
                        }
                    } header: { Text(place.placeName ?? String(localized: "Place")) }
                    Section {
                        Button("Remove", role: .destructive) { session.perform { try await $0.clearPlaceReminder(task: taskID) }; dismiss() }
                    }
                }
                PlaceSearchSection(header: place == nil ? String(localized: "Remind me at a place") : String(localized: "Change the place")) { c, name in
                    choose(c, name: name, existing: place)
                }
            }
            .navigationTitle("Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    /// A place picked: a new reminder (arriving, 150 m), or the same one moved.
    func choose(_ c: CLLocationCoordinate2D, name: String, existing: ReminderRecord?) {
        let radius = existing?.radius ?? PlaceLimits.defaultRadius
        let trigger = PlaceTrigger(rawValue: existing?.placeTrigger ?? "") ?? .arrive
        let id = taskID
        session.perform { try await $0.setPlaceReminder(task: id, latitude: c.latitude, longitude: c.longitude, radius: radius, name: name, trigger: trigger) }
    }

    func save(_ p: ReminderRecord, radius: Int? = nil, trigger: PlaceTrigger? = nil) {
        guard let lat = p.latitude, let lon = p.longitude else { return }
        let id = taskID, name = p.placeName
        let r = radius ?? p.radius ?? PlaceLimits.defaultRadius
        let t = trigger ?? PlaceTrigger(rawValue: p.placeTrigger ?? "") ?? .arrive
        session.perform { try await $0.setPlaceReminder(task: id, latitude: lat, longitude: lon, radius: r, name: name, trigger: t) }
    }
}
