import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../engine/engine.dart';
import 'library_models.dart';

typedef PickImportPathsFn = Future<List<String>> Function();
typedef RunImportFn =
    Future<LibraryImportSummary> Function(
      List<String> paths, {
      bool moveFiles,
      bool importDuplicates,
    });
typedef FetchOverviewFn = Future<LibraryOverviewSummary> Function();

/// Sheet for importing photos into the Rust library catalog with duplicate & error reporting.
class ImportSheet extends StatefulWidget {
  const ImportSheet({
    super.key,
    this.pickPaths,
    this.runImport,
    this.fetchOverview,
  });

  final PickImportPathsFn? pickPaths;
  final RunImportFn? runImport;
  final FetchOverviewFn? fetchOverview;

  @override
  State<ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<ImportSheet> {
  bool _moveFiles = false;
  bool _importDuplicates = false;
  bool _busy = false;
  LibraryImportSummary? _lastReport;
  LibraryOverviewSummary? _overview;
  String? _error;

  Future<List<String>> _defaultPickPaths() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
    );
    return [for (final f in files) if (f.path != null) f.path!];
  }

  Future<LibraryImportSummary> _defaultRunImport(
    List<String> paths, {
    bool moveFiles = false,
    bool importDuplicates = false,
  }) async {
    final report = await AxEngine.importPhotos(
      paths,
      moveFiles: moveFiles,
      importDuplicates: importDuplicates,
    );
    return LibraryImportSummary.fromRust(report);
  }

  Future<LibraryOverviewSummary> _defaultFetchOverview() async {
    final o = await AxEngine.libraryOverview();
    return LibraryOverviewSummary.fromRust(o);
  }

  Future<void> _onImportPressed() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final paths = await (widget.pickPaths ?? _defaultPickPaths)();
      if (paths.isEmpty) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final report = await (widget.runImport ?? _defaultRunImport)(
        paths,
        moveFiles: _moveFiles,
        importDuplicates: _importDuplicates,
      );
      final overview = await (widget.fetchOverview ?? _defaultFetchOverview)();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lastReport = report;
        _overview = overview;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${report.importedCount}, duplicates ${report.duplicates}, failed ${report.failedFiles.length}',
          ),
        ),
      );
    } catch (e, st) {
      axLog(
        LogDomain.gallery,
        'Import failed: $e',
        level: LogLevel.warning,
        error: '$e',
        stack: '$st',
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Import Photos',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SwitchListTile(
            key: const Key('import-move-toggle'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Move files into library'),
            value: _moveFiles,
            onChanged: (v) => setState(() => _moveFiles = v),
          ),
          SwitchListTile(
            key: const Key('import-duplicates-toggle'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Import duplicates'),
            value: _importDuplicates,
            onChanged: (v) => setState(() => _importDuplicates = v),
          ),
          if (_overview != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Library: ${_overview!.total} total (${_overview!.edited} edited)',
                key: const Key('import-overview-text'),
              ),
            ),
          if (_lastReport != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Imported: ${_lastReport!.importedCount} • Duplicates: ${_lastReport!.duplicates} • Failed: ${_lastReport!.failedFiles.length}',
                    key: const Key('import-report-summary'),
                  ),
                  for (final f in _lastReport!.failedFiles)
                    Text(
                      f,
                      style: TextStyle(color: scheme.error, fontSize: 12),
                    ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                key: const Key('import-error-text'),
                style: TextStyle(color: scheme.error),
              ),
            ),
          FilledButton.icon(
            key: const Key('import-pick-btn'),
            onPressed: _busy ? null : _onImportPressed,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_busy ? 'Importing...' : 'Select Photos to Import'),
          ),
        ],
      ),
    );
  }
}
