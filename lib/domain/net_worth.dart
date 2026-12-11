/// The one definition of 淨資產 shared by 總覽, 資產 and 財務報表.
///
/// Every figure is already converted to the default currency. Net worth is
/// always `存款 + 投資現值 + 代訂應收款 − 信用卡待繳 − 電信帳單待繳`, so a page
/// that shows the parts can be added up by hand to the total it shows.
class NetWorthBreakdown {
  const NetWorthBreakdown({
    required this.accounts,
    required this.investments,
    required this.receivablesMinor,
    required this.cardLiabilityMinor,
    required this.telecomLiabilityMinor,
  });

  /// Asset-account balances (signed: an overdrawn account is negative).
  final List<NetWorthLine> accounts;

  /// Market value of each held product.
  final List<NetWorthLine> investments;

  /// 代訂應收款: what other people still owe for orders.
  final int receivablesMinor;

  /// 信用卡待繳: unbilled card charges plus unpaid bill balances.
  final int cardLiabilityMinor;

  /// 電信帳單待繳: telecom-billed expenses not yet paid.
  final int telecomLiabilityMinor;

  int get depositTotalMinor =>
      accounts.fold(0, (sum, line) => sum + line.amountMinor);
  int get investmentValueMinor =>
      investments.fold(0, (sum, line) => sum + line.amountMinor);
  int get totalAssetsMinor =>
      depositTotalMinor + investmentValueMinor + receivablesMinor;
  int get totalLiabilitiesMinor => cardLiabilityMinor + telecomLiabilityMinor;
  int get netWorthMinor => totalAssetsMinor - totalLiabilitiesMinor;
}

class NetWorthLine {
  const NetWorthLine({required this.label, required this.amountMinor});

  final String label;
  final int amountMinor;
}
