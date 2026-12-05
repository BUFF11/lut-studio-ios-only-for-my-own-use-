import SwiftUI

struct SplitCompareView: View {
    let originalImage: UIImage
    let gradedImage: UIImage
    let splitMode: Bool

    @State private var splitRatio: CGFloat = 0.5
    @State private var isHoldingOriginal = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if splitMode {
                    Image(uiImage: gradedImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)

                    Image(uiImage: originalImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle()
                                    .frame(width: max(0, geo.size.width * splitRatio))
                                Spacer(minLength: 0)
                            }
                        )

                    // Divider handle
                    let lineX = geo.size.width * splitRatio
                    ZStack {
                        Rectangle()
                            .fill(Color.white.opacity(0.9))
                            .frame(width: 2)
                            .shadow(color: .black.opacity(0.5), radius: 2)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 28, height: 28)
                            .shadow(color: .black.opacity(0.45), radius: 4)
                            .overlay(
                                Image(systemName: "arrow.left.and.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.black)
                            )
                    }
                    .position(x: lineX, y: geo.size.height * 0.5)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                splitRatio = min(max(value.location.x / max(geo.size.width, 1), 0.05), 0.95)
                            }
                    )

                    VStack {
                        HStack {
                            compareBadge("原图")
                            Spacer()
                            compareBadge("调色后")
                        }
                        Spacer()
                    }
                    .padding(12)
                } else {
                    Image(uiImage: isHoldingOriginal ? originalImage : gradedImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !isHoldingOriginal { isHoldingOriginal = true }
                                }
                                .onEnded { _ in
                                    isHoldingOriginal = false
                                }
                        )

                    VStack {
                        HStack {
                            compareBadge(isHoldingOriginal ? "正在查看原图" : "长按画面对比原图")
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(12)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func compareBadge(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.55), in: Capsule())
    }
}
