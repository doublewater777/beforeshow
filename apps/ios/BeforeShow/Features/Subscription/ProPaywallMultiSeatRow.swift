import SwiftUI

/// 年度订阅卡片下方的紧凑拼单席位选择条（仅在 iOS 27.3+ 返回多人阶梯价时出现）。
struct ProPaywallMultiSeatRow: View {
    let pricing: ProMultiSeatPricing
    @Binding var selectedSeats: Int
    var isDisabled: Bool = false

    private var isMultiSeat: Bool { selectedSeats >= 2 }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(BSLocalization.text("和搭子拼单"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                        .lineLimit(1)

                    if let badge = badgeText {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(BSColor.Stage.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(BSColor.Stage.accent.opacity(isMultiSeat ? 0.16 : 0.10))
                            .clipShape(Capsule())
                    }
                }

                if let subtitle = subtitleText {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(BSColor.Stage.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            stepperControl
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(
            isMultiSeat
                ? BSColor.Stage.accent.opacity(0.08)
                : Color.white.opacity(0.035)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    isMultiSeat ? BSColor.Stage.accent.opacity(0.38) : BSColor.Stage.border,
                    lineWidth: 1
                )
        )
        .disabled(isDisabled)
    }

    private var stepperControl: some View {
        HStack(spacing: 6) {
            stepButton(systemName: "minus", enabled: selectedSeats > 1) {
                selectedSeats = max(1, selectedSeats - 1)
            }

            Text(BSLocalization.format("%lld 人", selectedSeats))
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(BSColor.Stage.foreground)
                .frame(minWidth: 34)
                .multilineTextAlignment(.center)

            stepButton(systemName: "plus", enabled: selectedSeats < pricing.maxSelectableSeats) {
                selectedSeats = min(pricing.maxSelectableSeats, selectedSeats + 1)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.05))
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(BSColor.Stage.border, lineWidth: 1)
        )
    }

    private func stepButton(
        systemName: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(enabled ? BSColor.Stage.foreground : BSColor.Stage.dim.opacity(0.45))
                .frame(width: 26, height: 26)
                .background(enabled ? Color.white.opacity(0.08) : Color.clear)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var badgeText: String? {
        if let pct = pricing.savingsPercent(for: selectedSeats) {
            return BSLocalization.format("省 %lld%%", pct)
        }
        return BSLocalization.text("2 人起更省")
    }

    private var subtitleText: String? {
        if isMultiSeat, let current = pricing.tier(for: selectedSeats) {
            if let next = pricing.nextDiscountTier(after: selectedSeats) {
                return BSLocalization.format(
                    "%@/人·年 · %lld 人起 %@",
                    current.perSeatDisplayPrice,
                    next.minimumSeats,
                    next.perSeatDisplayPrice
                )
            }
            return BSLocalization.format("%@/人·年 · 付款后邀请共享", current.perSeatDisplayPrice)
        }
        if let firstDiscount = pricing.nextDiscountTier(after: 1) {
            return BSLocalization.format(
                "%lld 人起 %@/人·年",
                firstDiscount.minimumSeats,
                firstDiscount.perSeatDisplayPrice
            )
        }
        return nil
    }
}
