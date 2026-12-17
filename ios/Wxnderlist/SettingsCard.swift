import SwiftUI

/// A section of Settings: a card of rows, with a little more room above the first row and below
/// the last one, whichever rows show.
struct SettingsCard<Rows: View, Header: View, Footer: View>: View {
    static var edge: CGFloat { 6 }
    @ViewBuilder let rows: Rows
    @ViewBuilder let header: Header
    @ViewBuilder let footer: Footer

    var body: some View {
        Section {
            Group(subviews: rows) { rows in
                ForEach(rows) { row in
                    row.padding(.top, row.id == rows.first?.id ? Self.edge : 0)
                        .padding(.bottom, row.id == rows.last?.id ? Self.edge : 0)
                }
            }
        } header: { header } footer: { footer }
    }
}

extension SettingsCard where Header == EmptyView, Footer == EmptyView {
    init(@ViewBuilder rows: () -> Rows) { self.init(rows: rows, header: { EmptyView() }, footer: { EmptyView() }) }
}

extension SettingsCard where Header == Text, Footer == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) { self.init(rows: rows, header: { Text(title) }, footer: { EmptyView() }) }
}

extension SettingsCard where Header == EmptyView {
    init(@ViewBuilder rows: () -> Rows, @ViewBuilder footer: () -> Footer) { self.init(rows: rows, header: { EmptyView() }, footer: footer) }
}

extension SettingsCard where Footer == EmptyView {
    init(@ViewBuilder rows: () -> Rows, @ViewBuilder header: () -> Header) { self.init(rows: rows, header: header, footer: { EmptyView() }) }
}
