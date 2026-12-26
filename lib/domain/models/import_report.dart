import 'managed_app.dart';

class ImportAppInfo {
  final String packageName;
  final String displayName;

  const ImportAppInfo({required this.packageName, required this.displayName});
}

/// One app in an [ImportReport] and how many of its rules came with it.
class ImportReportApp {
  final ManagedApp app;
  final int ruleCount;

  const ImportReportApp({required this.app, required this.ruleCount});
}

/// Results for an optional backup section. App names identify the selection,
/// while counts describe what was actually restored or skipped.
class ImportReportDataSection {
  final List<ImportAppInfo> apps;
  final List<String> categories;
  final String mode;
  final int restored;
  final int skipped;
  final int? digestWindows;
  final bool sourceCoverageSkipped;

  const ImportReportDataSection({
    required this.apps,
    this.categories = const [],
    required this.mode,
    required this.restored,
    required this.skipped,
    this.digestWindows,
    this.sourceCoverageSkipped = false,
  });
}

/// What a .notiflow backup import did, shown in the import summary sheet.
class ImportReport {
  /// Installed apps whose rules are now active.
  final List<ImportReportApp> imported;

  /// Uninstalled apps kept in the vault; rules apply once the app is installed.
  final List<ImportReportApp> waiting;

  /// Uninstalled apps the user chose to exclude; nothing was imported for them.
  final List<ImportReportApp> skipped;

  /// Names of the saved rules (templates) included in the backup.
  final List<String> savedRules;
  final int skippedRuleConflicts;
  final int skippedSavedRuleConflicts;
  final bool settingsRestored;
  final bool appCategoriesRestored;
  final int? globalVipsRestored;
  final ImportReportDataSection? activity;
  final ImportReportDataSection? insights;

  const ImportReport({
    this.imported = const [],
    this.waiting = const [],
    this.skipped = const [],
    this.savedRules = const [],
    this.skippedRuleConflicts = 0,
    this.skippedSavedRuleConflicts = 0,
    this.settingsRestored = false,
    this.appCategoriesRestored = false,
    this.globalVipsRestored,
    this.activity,
    this.insights,
  });

  int get importedRuleCount => imported.fold(0, (sum, a) => sum + a.ruleCount);
}
