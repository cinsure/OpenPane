import SwiftUI
import AppKit

enum SplitAxis {
    case horizontal
    case vertical
}

struct ResizableSplitView<First: View, Second: View>: View {
    let axis: SplitAxis
    @State private var fraction: CGFloat
    let minFraction: CGFloat
    let maxFraction: CGFloat
    @ViewBuilder let first: () -> First
    @ViewBuilder let second: () -> Second

    @State private var isHoveringDivider = false
    @State private var isDragging = false
    @State private var dragStartFraction: CGFloat?

    init(
        axis: SplitAxis,
        initialFraction: CGFloat = 0.5,
        minFraction: CGFloat = 0.18,
        maxFraction: CGFloat = 0.82,
        @ViewBuilder first: @escaping () -> First,
        @ViewBuilder second: @escaping () -> Second
    ) {
        self.axis = axis
        self._fraction = State(initialValue: initialFraction)
        self.minFraction = minFraction
        self.maxFraction = maxFraction
        self.first = first
        self.second = second
    }

    var body: some View {
        GeometryReader { geo in
            let totalLength = axis == .horizontal ? geo.size.width : geo.size.height
            let dividerThickness: CGFloat = 7
            let usableLength = max(1, totalLength - dividerThickness)
            let firstLength = max(0, usableLength * fraction)
            let secondLength = max(0, usableLength - firstLength)

            if axis == .horizontal {
                HStack(spacing: 0) {
                    first()
                        .frame(width: firstLength, height: geo.size.height)
                    dividerHandle(usableLength: usableLength)
                        .frame(width: dividerThickness, height: geo.size.height)
                    second()
                        .frame(width: secondLength, height: geo.size.height)
                }
            } else {
                VStack(spacing: 0) {
                    first()
                        .frame(width: geo.size.width, height: firstLength)
                    dividerHandle(usableLength: usableLength)
                        .frame(width: geo.size.width, height: dividerThickness)
                    second()
                        .frame(width: geo.size.width, height: secondLength)
                }
            }
        }
        .coordinateSpace(name: "splitSpace")
    }

    private func dividerHandle(usableLength: CGFloat) -> some View {
        ZStack {
            Color.clear
            Rectangle()
                .fill(isDragging || isHoveringDivider ? Color.accentColor.opacity(0.65) : Color(nsColor: .separatorColor))
                .frame(
                    width: axis == .horizontal ? (isDragging || isHoveringDivider ? 2 : 1) : nil,
                    height: axis == .vertical ? (isDragging || isHoveringDivider ? 2 : 1) : nil
                )
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringDivider = hovering
            if hovering {
                (axis == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
            } else {
                NSCursor.pop()
            }
        }
        .onTapGesture(count: 2) {
            withAnimation(.easeInOut(duration: 0.16)) {
                fraction = 0.5
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .named("splitSpace"))
                .onChanged { value in
                    isDragging = true
                    let base = dragStartFraction ?? fraction
                    if dragStartFraction == nil {
                        dragStartFraction = fraction
                    }
                    let delta = axis == .horizontal ? value.translation.width : value.translation.height
                    let newFraction = base + (delta / usableLength)
                    fraction = min(max(newFraction, minFraction), maxFraction)
                }
                .onEnded { _ in
                    isDragging = false
                    dragStartFraction = nil
                }
        )
    }
}
