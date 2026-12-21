import SwiftUI

struct ProPaywallView: View {
    @AppStorage(ProEntitlementStorage.appStorageKey) private var entitlementRawValue = ""
    @State private var products = ProSubscriptionCatalog.defaultProducts
    @State private var isLoadingProducts = false
    @State private var productsLoadFailed = false
    @State private var purchasingProductID: String?
    @State private var message: String?
    @State private var selectedPlan: ProSubscriptionPlan = .yearly
    @State private var selectedSeats = 1
    @State private var multiSeatOriginalTransactionID: UInt64?
    @State private var selectedWinbackPlan: ProSubscriptionPlan = .yearlyDiscount
    @State private var showsWinback: Bool
    @State private var didPurchase = false
    /// 点「暂时不要」置 true：挽留 sheet 关闭时连带关闭 paywall；下拉收起则保留 paywall。
    @State private var winbackDeclined = false
    @State private var legalPage: BSInAppBrowserPage?
    @State private var isShowingOfferCodeRedemption = false
    @State private var paywallPresentedAt = Date()
    @State private var didTrackPaywallClosed = false
    /// 已上报过营收的 transaction ID，防止同笔交易被重复计营收。
    @State private var reportedRevenueTransactionIDs: Set<String> = []
    /// 本次付费墙展示的实验分组快照：文案与曝光都读它，避免两处取值不一致。
    @State private var winbackExperiment = WinbackCopyExperiment(variant: .control, isFlagResolved: false)

    private let store: any ProSubscriptionStore
    private let showsCloseButton: Bool
    /// sheet 场景下的关闭回调；nil 表示无关闭入口（挽留逻辑不启用）。
    private let onRequestDismiss: (() -> Void)?

    init(
        store: any ProSubscriptionStore = ProPaywallView.defaultStore(),
        showsCloseButton: Bool = false,
        initiallyShowsWinback: Bool = false,
        onRequestDismiss: (() -> Void)? = nil
    ) {
        self.store = store
        self.showsCloseButton = showsCloseButton
        self.onRequestDismiss = onRequestDismiss
        _showsWinback = State(initialValue: initiallyShowsWinback)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            background

            // One screen, no scrolling: on shorter phones the hero drops its light beams first.
            VStack(spacing: 0) {
                ViewThatFits(in: .vertical) {
                    content(showsBeams: true)
                    content(showsBeams: false)
                }
                .frame(maxHeight: .infinity)

                if !entitlement.isProActive {
                    purchaseBar
                }
            }

            if showsCloseButton {
                BSChromeIconButton(
                    systemName: "xmark",
                    accessibilityLabel: BSLocalization.text("关闭"),
                    action: handleClose
                )
                .padding(.trailing, 18)
                .padding(.top, BSSpacing.sm)
            }
        }
        .preferredColorScheme(.dark)
        .navigationBarTitleDisplayMode(.inline)
        .postHogScreenView("pro_paywall")
        .task {
            paywallPresentedAt = Date()
            registerWinbackCopyExperiment()
            ProductAnalytics.capture(.proPaywallViewed)
            await loadProducts()
            multiSeatOriginalTransactionID = await store.activeMultiSeatOriginalTransactionID()
        }
        .onDisappear {
            guard !didTrackPaywallClosed else { return }
            didTrackPaywallClosed = true
            let duration = max(0, Int(Date().timeIntervalSince(paywallPresentedAt)))
            ProductAnalytics.capture(.paywallClosed(durationSeconds: duration))
        }
        .sheet(item: $legalPage) { page in
            BSInAppBrowser(page: page)
        }
        .offerCodeRedemption(isPresented: $isShowingOfferCodeRedemption) { _ in
            Task {
                await ProEntitlementSyncDelegate.shared.refreshFromServer()
            }
        }
        .sheet(
            isPresented: Binding(
                get: { showsWinback && !entitlement.isProActive },
                set: { showsWinback = $0 }
            ),
            onDismiss: {
                // 下拉收起挽留只是回到 paywall；点「暂时不要」或购买成功才连带关闭。
                if winbackDeclined || didPurchase {
                    onRequestDismiss?()
                }
            }
        ) {
            BSDrawerSheet(detent: .height(430), fitsContent: true) {
                winbackContent
            }
        }
    }

    // MARK: - Presentation sections

    private var background: some View {
        ProPaywallBackground()
    }

    private func content(showsBeams: Bool) -> some View {
        // The hero's beams soak up leftover height, then the rest goes above them; the card stays close under the title.
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ProPaywallHero(
                showsCloseButton: showsCloseButton,
                showsBeams: showsBeams,
                showsSummary: !entitlement.isProActive
            )
            if !showsBeams { Spacer(minLength: 0) }

            VStack(spacing: 12) {
                if entitlement.isProActive {
                    activeCard
                    benefitCard
                    if let message {
                        noteText(message)
                    }
                    linksRow
                } else {
                    if case .expired = entitlement {
                        noteText(BSLocalization.text("Pro 已过期，已有本地内容仍可查看和编辑。"))
                    }
                    benefitCard
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 20)
        .padding(.top, showsCloseButton ? 8 : BSSpacing.md)
        .padding(.bottom, 14)
        .bsAdaptiveContentWidth()
    }

    private var benefitCard: some View {
        ProPaywallBenefitCard()
    }

    private var planCards: some View {
        ProPaywallPlanSelectionView(
            plans: ProSubscriptionCatalog.standardPlans,
            selectedPlan: selectedPlan,
            product: product(for:),
            priceAmount: priceAmount(for:),
            onSelect: { selectedPlan = $0 }
        )
    }

    // MARK: - CTA 与说明

    /// Plans, the buy button and the small print, at the bottom within thumb reach.
    private var purchaseBar: some View {
        VStack(spacing: 12) {
            if let message {
                noteText(message)
            }
            planCards
            if selectedPlan == .yearly, let seatPricing = yearlyMultiSeatPricing {
                ProPaywallMultiSeatRow(
                    pricing: seatPricing,
                    selectedSeats: $selectedSeats,
                    isDisabled: purchasingProductID != nil
                )
            }
            ctaButton
            if productsLoadFailed {
                Button {
                    Task {
                        await loadProducts()
                    }
                } label: {
                    Text(BSLocalization.text("重试"))
                        .font(.system(size: 11))
                        .foregroundStyle(BSColor.Stage.accent)
                }
            }
            ctaNote
            linksRow
                .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 14)
        .bsAdaptiveContentWidth()
        .frame(maxWidth: .infinity)
    }

    private var ctaButton: some View {
        Button {
            Task {
                await purchase(selectedPlan)
            }
        } label: {
            HStack {
                if let productID = product(for: selectedPlan)?.id, purchasingProductID == productID {
                    ProgressView()
                        .tint(.black)
                }
                Text(ctaTitle)
            }
        }
        .buttonStyle(BSPrimaryButtonStyle())
        .disabled(purchasingProductID != nil || product(for: selectedPlan)?.isAvailable != true)
    }

    private var ctaTitle: String {
        guard product(for: selectedPlan)?.isAvailable == true else {
            return BSLocalization.text("价格暂不可用")
        }
        let seats = effectiveSeats(for: selectedPlan)
        return ProPaywallCopy.ctaTitle(
            selectedPlan,
            price: ctaPrice(for: selectedPlan, seats: seats),
            seats: seats
        )
    }

    /// CTA 上的紧凑价格：金额 + 紧凑周期（/年；买断档不带周期）。
    /// store 的 displayPrice 不含周期，这里由方案补上。
    private func ctaPrice(for plan: ProSubscriptionPlan, seats: Int = 1) -> String {
        let amount: String
        if plan == .yearly, seats > 1,
           let formattedTotal = yearlyMultiSeatPricing?.formattedTotalPrice(for: seats) {
            amount = formattedTotal
        } else {
            amount = priceAmount(for: plan)
        }
        switch plan {
        case .yearly, .yearlyDiscount:
            return BSLocalization.format("%@/年", amount)
        case .lifetime, .lifetimeDiscount:
            return amount
        }
    }

    /// Every plan's note is laid out and only the selected one shows, so switching plans never changes the
    /// bar's height and nothing above it jumps.
    private var ctaNote: some View {
        ZStack(alignment: .top) {
            ForEach(ProSubscriptionCatalog.standardPlans, id: \.self) { plan in
                Text(ProPaywallCopy.ctaNote(plan, seats: effectiveSeats(for: plan)))
                    .font(.system(size: 10.5))
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(BSColor.Stage.dim)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(plan == selectedPlan ? 1 : 0)
                    .accessibilityHidden(plan != selectedPlan)
            }
        }
        .padding(.horizontal, 7)
    }

    private var activeCard: some View {
        ProPaywallActiveCard(
            showsManageMultiSeat: multiSeatOriginalTransactionID != nil,
            onManageMultiSeat: {
                guard let id = multiSeatOriginalTransactionID else { return }
                Task {
                    do {
                        try await StoreKitMultiSeatBridge.presentInvitationSheet(originalTransactionID: id)
                    } catch {
                        message = BSLocalization.text("暂时无法打开成员管理。")
                    }
                }
            }
        )
    }

    private func noteText(_ text: String) -> some View {
        ProPaywallNote(text: text)
    }

    private var linksRow: some View {
        ProPaywallLinksRow(
            isDisabled: purchasingProductID != nil,
            onRestore: {
                Task {
                    await restore()
                }
            },
            onRedeemCode: {
                isShowingOfferCodeRedemption = true
            },
            onPrivacy: {
                legalPage = BSInAppBrowserPage(url: localizedSiteURL(ProPaywallCopy.privacyURL))
            },
            onTerms: {
                legalPage = BSInAppBrowserPage(url: localizedSiteURL(ProPaywallCopy.termsURL))
            }
        )
    }

    // MARK: - Winback presentation

    private var winbackContent: some View {
        // 文案与曝光都读同一份快照，避免 flag 加载完成后界面与事件分组不一致。
        ProPaywallWinbackView(
            selectedPlan: selectedWinbackPlan,
            purchasingProductID: purchasingProductID,
            product: product(for:),
            priceAmount: priceAmount(for:),
            standardPriceAmount: standardPriceAmount(for:),
            ctaPrice: { ctaPrice(for: $0) },
            saveLabel: { ProPaywallCopy.winbackSaveLabel($0, variant: winbackExperiment.variant) },
            onSelect: { selectedWinbackPlan = $0 },
            onPurchase: { plan in
                Task {
                    await purchase(plan)
                }
            },
            onDecline: {
                winbackDeclined = true
                showsWinback = false
            }
        )
    }

    // MARK: - 数据与行为

    private var entitlement: ProEntitlementState {
        ProEntitlementStorage.decode(entitlementRawValue)
    }

    private func product(for plan: ProSubscriptionPlan) -> ProSubscriptionProduct? {
        products.first { $0.plan == plan }
    }

    private var yearlyMultiSeatPricing: ProMultiSeatPricing? {
        guard let pricing = product(for: .yearly)?.multiSeatPricing,
              pricing.hasDiscountTiers else {
            return nil
        }
        return pricing
    }

    private func effectiveSeats(for plan: ProSubscriptionPlan) -> Int {
        guard plan == .yearly, let pricing = yearlyMultiSeatPricing else { return 1 }
        return min(max(1, selectedSeats), pricing.maxSelectableSeats)
    }

    /// 价格字符串只保留金额部分（去掉「/年」后缀），周期由方案推导，
    /// 这样 store 的 displayPrice（不含周期）和 fallback 文案都能用。
    /// 未从 store 拿到的方案只显示「价格暂不可用」，不展示 catalog USD 参考价。
    private func priceAmount(for plan: ProSubscriptionPlan) -> String {
        guard let product = product(for: plan), product.isAvailable else {
            return BSLocalization.text("价格暂不可用")
        }
        let priceText = product.priceText
        return priceText.components(separatedBy: "/").first ?? priceText
    }

    /// 挽留价对应的标准价划线金额：特惠年度 → 年度，特惠终身 → 终身。
    private func standardPriceAmount(for winbackPlan: ProSubscriptionPlan) -> String {
        let standardPlan: ProSubscriptionPlan = winbackPlan == .yearlyDiscount ? .yearly : .lifetime
        guard product(for: standardPlan)?.isAvailable == true else { return "" }
        return priceAmount(for: standardPlan)
    }

    private func handleClose() {
        if entitlement.isProActive || didPurchase {
            onRequestDismiss?()
        } else {
            showsWinback = true
        }
    }

    /// 把实验分组写进 super properties，使同会话的购买 / 关闭事件都带 `$feature/winback-save-copy-variant`，
    /// PostHog 里能按 variant 对比付费墙转化。flag 未命中时注销该 key，事件不带残留分组。
    @MainActor
    private func registerWinbackCopyExperiment() {
        // 一次取值固定成本次展示的分组，之后文案与事件都读这个快照。
        winbackExperiment = WinbackCopyExperiment.resolve(
            variantKey: RemoteConfig.variantKey(RemoteConfig.FlagKey.winbackSaveCopyVariant)
        )
        ProductAnalytics.registerExperiment(winbackExperiment)
    }

    /// 报一次 `$revenue`。金额来自 store 整理的「交易实收」而不是商品标价，
    /// 免费试用 / 零元交易在模型层就被判为无营收；同笔交易只报一次。
    @MainActor
    private func captureRevenueIfNeeded(
        _ revenue: ProPurchaseRevenue?,
        transactionID: String?
    ) {
        guard let revenue, revenue.amount > 0 else { return }
        if let transactionID, reportedRevenueTransactionIDs.contains(transactionID) { return }
        if let transactionID { reportedRevenueTransactionIDs.insert(transactionID) }
        ProductAnalytics.captureRevenue(revenue.amount, currency: revenue.currency)
    }

    @MainActor
    private func loadProducts() async {
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        productsLoadFailed = false
        do {
            let loadedProducts = try await store.loadProducts()
            guard !loadedProducts.isEmpty else {
                productsLoadFailed = true
                message = BSLocalization.text("暂时无法加载 App Store 价格。")
                return
            }
            // 只保留 store 实际返回的方案；缺失方案仍用 catalog 占位，
            // 但 isAvailable == false，UI 显示「价格暂不可用」并禁用 CTA，
            // 不会用自定义 USD 参考价冒充真实 App Store 价格。
            products = ProSubscriptionCatalog.defaultProducts.map { fallback in
                loadedProducts.first { $0.plan == fallback.plan } ?? fallback
            }
        } catch {
            productsLoadFailed = true
            message = BSLocalization.text("暂时无法加载 App Store 价格。")
        }
    }

    @MainActor
    private func purchase(_ plan: ProSubscriptionPlan) async {
        guard let product = product(for: plan) else { return }
        let seats = effectiveSeats(for: plan)
        ProductAnalytics.capture(.purchaseTapped(plan: plan.rawValue, price: ctaPrice(for: plan, seats: seats)))
        purchasingProductID = product.id
        defer { purchasingProductID = nil }

        do {
            let outcome = try await store.purchase(productID: product.id, seats: seats)
            let purchased = outcome.entitlement
            // 商店可能「没取消但也没给出有效权益」（权益同步延迟 / RC 侧未就绪）。
            // 这种结果不能走成功路径：既不记 proPurchaseCompleted，也不显示「已启用」。
            guard purchased.isProActive else {
                ProductAnalytics.capture(.proPurchaseFailed(plan: plan.rawValue))
                message = BSLocalization.text("购买暂时没有完成。")
                return
            }

            entitlementRawValue = ProEntitlementStorage.encode(purchased)
            ProductAnalytics.capture(.proPurchaseCompleted(plan: plan.rawValue))
            captureRevenueIfNeeded(
                outcome.revenue,
                transactionID: outcome.transactionID
            )
            multiSeatOriginalTransactionID = await store.activeMultiSeatOriginalTransactionID()
            didPurchase = true
            message = BSLocalization.text("Pro 已启用。")
            withAnimation(.easeOut(duration: BSMotion.interface)) {
                showsWinback = false
            }
        } catch ProSubscriptionError.purchaseCancelled {
            ProductAnalytics.capture(.purchaseCancelled(plan: plan.rawValue))
            message = nil
        } catch ProSubscriptionError.winbackNotAvailableWhileActive {
            // 模型层拒绝：当前已是 Pro，挽留方案会与已有订阅重叠，直接关闭挽留态。
            showsWinback = false
            message = BSLocalization.text("当前已是 Pro，挽留方案不适用。")
        } catch {
            ProductAnalytics.capture(.purchaseFailed(plan: plan.rawValue, errorCode: (error as NSError).code))
            ProductAnalytics.capture(.proPurchaseFailed(plan: plan.rawValue))
            message = BSLocalization.text("购买暂时没有完成。")
        }
    }

    @MainActor
    private func restore() async {
        purchasingProductID = "restore"
        defer { purchasingProductID = nil }

        do {
            let entitlement = try await store.restorePurchases()
            entitlementRawValue = ProEntitlementStorage.encode(entitlement)
            multiSeatOriginalTransactionID = await store.activeMultiSeatOriginalTransactionID()
            ProductAnalytics.capture(.proRestored)
            didPurchase = true
            message = BSLocalization.text("已恢复 Pro。")
        } catch ProSubscriptionError.nothingToRestore {
            message = BSLocalization.text("没有找到可恢复的 Pro。")
        } catch {
            message = BSLocalization.text("恢复购买暂时没有完成。")
        }
    }

    static func defaultStore() -> any ProSubscriptionStore {
        ProPaywallStoreFactory.makeDefault()
    }
}

