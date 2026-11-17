import SwiftUI

extension View {
    /// Presents Apple's offer-code sheet through `backend` while `isPresented` is true.
    ///
    /// `StoreKitBackend` calls `AppStore.presentOfferCodeRedeemSheet`. A fake records the
    /// presentation so tests can grant an entitlement without a code string.
    /// The completion result means the sheet finished, not that a product was redeemed.
    /// Read ``StoreBackend/currentEntitlements()`` after the transaction observer runs.
    ///
    /// Apps that already use SwiftUI's `offerCodeRedemption(isPresented:onCompletion:)` can keep
    /// that modifier. Redeemed codes still arrive on `Transaction.updates` when a
    /// ``StoreKitBackend`` observer is running. This overload exists so the same call works
    /// with a fake backend.
    public func offerCodeRedemption(
        isPresented: Binding<Bool>,
        backend: any StoreBackend,
        onCompletion: @escaping (Result<Void, Error>) -> Void = { _ in }
    ) -> some View {
        modifier(
            OfferCodeRedemptionModifier(
                isPresented: isPresented,
                backend: backend,
                onCompletion: onCompletion
            )
        )
    }
}

private struct OfferCodeRedemptionModifier: ViewModifier {
    @Binding var isPresented: Bool
    let backend: any StoreBackend
    let onCompletion: (Result<Void, Error>) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: isPresented) { _, presented in
            guard presented else { return }
            Task { @MainActor in
                let result: Result<Void, Error>
                do {
                    try await backend.presentOfferCodeRedemption()
                    result = .success(())
                } catch {
                    result = .failure(error)
                }
                isPresented = false
                onCompletion(result)
            }
        }
    }
}
