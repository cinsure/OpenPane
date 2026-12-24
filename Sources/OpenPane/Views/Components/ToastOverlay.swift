import SwiftUI

struct ToastOverlay: View {
    let message: ToastMessage?

    var body: some View {
        VStack {
            Spacer()
            if let message {
                HStack(spacing: 8) {
                    Image(systemName: message.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(message.isError ? Color.red : Color.accentColor)
                    Text(message.text)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.14), radius: 12, y: 4)
                .padding(.bottom, 34)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: message?.id)
        .allowsHitTesting(false)
    }
}
