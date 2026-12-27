import SwiftUI

public struct RootView: View {
    public init() {}

    public var body: some View {
        TimelineDemoView()
            .frame(minWidth: 1360, minHeight: 860)
            .tint(InstrumentColor.focus.color)
            .background(InstrumentColor.desk.color)
    }
}
