import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../api/supplier_v21_api.dart';
import '../design/buildto_components.dart';
import 'supplier_application_models.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

typedef PrivateEvidenceSelection = ({
  String mediaId,
  SupplierEvidenceType type,
});
typedef EvidenceUpload = Future<String> Function(
    Uint8List bytes, String mimeType);

class PrivateEvidenceLinkSheet extends StatefulWidget {
  const PrivateEvidenceLinkSheet({
    super.key,
    required this.upload,
    this.pickFile,
  });
  final EvidenceUpload upload;
  final Future<XFile?> Function()? pickFile;
  @override
  State<PrivateEvidenceLinkSheet> createState() =>
      _PrivateEvidenceLinkSheetState();
}

class _PrivateEvidenceLinkSheetState extends State<PrivateEvidenceLinkSheet> {
  SupplierEvidenceType type = SupplierEvidenceType.businessRegistration;
  XFile? file;
  bool busy = false;
  String? error;

  Future<void> choose() async {
    try {
      final selected = await (widget.pickFile?.call() ??
          openFile(
            acceptedTypeGroups: [
              XTypeGroup(
                label: SplyzoLanguageScope.of(
                  context,
                ).verificationDocuments,
                extensions: const ['pdf', 'jpg', 'jpeg', 'png'],
                mimeTypes: const ['application/pdf', 'image/jpeg', 'image/png'],
                uniformTypeIdentifiers: const [
                  'com.adobe.pdf',
                  'public.jpeg',
                  'public.png',
                ],
              ),
            ],
          ));
      if (!mounted || selected == null) return;
      final length = await selected.length();
      if (!mounted) return;
      if (length == 0 || length > 10 * 1024 * 1024) {
        setState(() => error = context.splyzo.chooseFileUpTo10Mb);
        return;
      }
      setState(() {
        file = selected;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = context.splyzo.couldNotOpenFilePickerTryAgain);
      }
    }
  }

  Future<void> confirm() async {
    final selected = file;
    if (busy || selected == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final extension = selected.name.split('.').last.toLowerCase();
      final mime = switch (extension) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        _ => throw const FormatException(),
      };
      final id = await widget.upload(await selected.readAsBytes(), mime);
      if (mounted) {
        Navigator.of(
          context,
        ).pop<PrivateEvidenceSelection>((mediaId: id, type: type));
      }
    } on SupplierV21Exception catch (failure) {
      if (mounted) {
        setState(
          () => error = switch (failure.problem) {
            SupplierV21Problem.authentication =>
              context.splyzo.yourSessionExpiredSignInAgain,
            SupplierV21Problem.network =>
              context.splyzo.uploadWasInterruptedCheckYourConnectionAnd,
            SupplierV21Problem.rateLimited =>
              context.splyzo.uploadLimitReachedPleaseTryLater,
            _ => context.splyzo.couldNotUploadThisDocumentPleaseRetry,
          },
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = context.splyzo.chooseValidPdfJpegOrPngUp);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !busy,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              12,
              24,
              MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BuildToSectionHeading(
                    title: SplyzoLanguageScope.of(
                      context,
                    ).uploadVerificationDocument,
                    subtitle:
                        SplyzoLanguageScope.of(context).privatePDFJPEGPNGUpMB,
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<SupplierEvidenceType>(
                    initialValue: type,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).documentType,
                    ),
                    items: SupplierEvidenceType.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(
                              SplyzoLanguageScope.of(
                                context,
                              ).evidenceTypeTitle(value.name),
                              maxLines: 2,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: busy
                        ? null
                        : (value) {
                            if (value != null) setState(() => type = value);
                          },
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: busy ? null : choose,
                    icon: const Icon(Icons.attach_file_rounded),
                    label: Text(
                      file == null
                          ? SplyzoLanguageScope.of(context).chooseDocument
                          : SplyzoLanguageScope.of(context).changeDocument,
                    ),
                  ),
                  if (file != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        file!.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  BuildToPrimaryButton(
                    label: SplyzoLanguageScope.of(context).uploadDocument,
                    icon: Icons.cloud_upload_outlined,
                    busy: busy,
                    onPressed: file == null ? null : confirm,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).accountAuthorizedReviewersAccessFileUploading,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
