import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../core/image_store.dart';
import '../core/l10n.dart';
import 'theme.dart';

/// Documentos em PDF da campanha (livros, mapas, handouts): o mestre importa
/// com um título e a capa à vista; todos abrem e leem dentro do VTT.
///
/// Cada documento: `{id, title, path}`. Nos jogadores, [resolve] troca o
/// caminho do mestre pelo arquivo já recebido (null = ainda chegando).
class DocumentsPanel extends StatelessWidget {
  const DocumentsPanel({
    super.key,
    required this.docs,
    required this.isDm,
    required this.onChanged,
    this.resolve,
  });

  final List<Map<String, dynamic>> docs;
  final bool isDm;
  final VoidCallback onChanged;
  final String? Function(String path)? resolve;

  String? _local(Map<String, dynamic> d) {
    final path = '${d['path'] ?? ''}';
    if (path.isEmpty) return null;
    final r = resolve == null ? path : resolve!(path);
    return r != null && File(r).existsSync() ? r : null;
  }

  Future<void> _import(BuildContext context) async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
    final src = picked.firstOrNull?.path;
    if (src == null || !context.mounted) return;
    final title = await showDocumentTitleDialog(context, src, p.basenameWithoutExtension(src));
    if (title == null) return;
    final dest = await ImageStore.import(src, 'documents');
    docs.add({'id': DateTime.now().microsecondsSinceEpoch.toRadixString(36), 'title': title, 'path': dest});
    onChanged();
  }

  Future<void> _rename(BuildContext context, Map<String, dynamic> d) async {
    final local = _local(d);
    if (local == null) return;
    final title = await showDocumentTitleDialog(context, local, '${d['title'] ?? ''}');
    if (title == null) return;
    d['title'] = title;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (isDm)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton.icon(
            key: const ValueKey('docs-import'),
            onPressed: () => _import(context),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(s.t('docs.import')),
          ),
        ),
      if (docs.isEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(s.t(isDm ? 'docs.emptyDm' : 'docs.empty'), style: const TextStyle(color: HubColors.textMuted)),
        ),
      Expanded(
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, childAspectRatio: 0.62, mainAxisSpacing: 8, crossAxisSpacing: 8),
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final d = docs[i];
            final local = _local(d);
            final title = '${d['title'] ?? ''}';
            return InkWell(
              key: ValueKey('doc-${d['id']}'),
              borderRadius: BorderRadius.circular(10),
              onTap: local == null ? null : () => openDocument(context, local, title),
              child: Container(
                decoration: BoxDecoration(
                  color: HubColors.panelLight.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: HubColors.gold.withValues(alpha: 0.3)),
                ),
                padding: const EdgeInsets.all(6),
                child: Column(children: [
                  Expanded(
                    child: local == null
                        ? Center(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const CircularProgressIndicator(strokeWidth: 2),
                              const SizedBox(height: 6),
                              Text(s.t('docs.downloading'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                            ]),
                          )
                        : DocumentCover(path: local),
                  ),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                    if (isDm)
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        iconSize: 18,
                        onSelected: (v) {
                          if (v == 'rename') {
                            _rename(context, d);
                          } else {
                            docs.remove(d);
                            onChanged();
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'rename', child: Text(s.t('docs.rename'))),
                          PopupMenuItem(value: 'remove', child: Text(s.t('docs.remove'))),
                        ],
                      ),
                  ]),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

/// Capa (1ª página) de um PDF.
class DocumentCover extends StatelessWidget {
  const DocumentCover({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: PdfDocumentViewBuilder.file(
          path,
          builder: (context, document) => document == null
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : PdfPageView(document: document, pageNumber: 1, maximumDpi: 72),
          errorBuilder: (context, error, stack) => const Center(child: Icon(Icons.broken_image_outlined, color: HubColors.textMuted)),
        ),
      );
}

/// Título do documento, com a capa à vista. Null = cancelou.
Future<String?> showDocumentTitleDialog(BuildContext context, String path, String initial) {
  final s = context.strings;
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(scrollable: true,
      title: Text(s.t('docs.titleDialog')),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(height: 300, child: DocumentCover(path: path)),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('docs-title'),
            controller: ctl,
            autofocus: true,
            decoration: InputDecoration(labelText: s.t('docs.title')),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim().isEmpty ? initial : v.trim()),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctl.text.trim().isEmpty ? initial : ctl.text.trim()),
          child: Text(s.t('common.confirm')),
        ),
      ],
    ),
  );
}

/// Abre o PDF em tela cheia, com rolagem, zoom e ir para a página.
Future<void> openDocument(BuildContext context, String path, String title) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _DocumentViewer(path: path, title: title)));

class _DocumentViewer extends StatefulWidget {
  const _DocumentViewer({required this.path, required this.title});
  final String path;
  final String title;

  @override
  State<_DocumentViewer> createState() => _DocumentViewerState();
}

class _DocumentViewerState extends State<_DocumentViewer> {
  final _ctl = PdfViewerController();
  int _page = 1;
  int _count = 0;

  Future<void> _goTo() async {
    final s = context.strings;
    final field = TextEditingController(text: '$_page');
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('docs.goTo')),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(suffixText: '/ $_count'),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(field.text)), child: Text(s.t('common.confirm'))),
        ],
      ),
    );
    if (n != null && _ctl.isReady) await _ctl.goToPage(pageNumber: n.clamp(1, _count));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: s.t('docs.prev'),
            icon: const Icon(Icons.chevron_left),
            onPressed: _page > 1 ? () => _ctl.goToPage(pageNumber: _page - 1) : null,
          ),
          TextButton(onPressed: _count == 0 ? null : _goTo, child: Text(_count == 0 ? '…' : '$_page / $_count')),
          IconButton(
            tooltip: s.t('docs.next'),
            icon: const Icon(Icons.chevron_right),
            onPressed: _page < _count ? () => _ctl.goToPage(pageNumber: _page + 1) : null,
          ),
        ],
      ),
      body: PdfViewer.file(
        widget.path,
        controller: _ctl,
        params: PdfViewerParams(
          backgroundColor: HubColors.background,
          onViewerReady: (doc, ctl) => setState(() => _count = doc.pages.length),
          onPageChanged: (n) {
            if (n != null && mounted) setState(() => _page = n);
          },
        ),
      ),
    );
  }
}
