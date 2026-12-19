import 'package:clock/clock.dart';
import '../../../finance/domain/services/cycle_expense_grouping.dart';
import 'package:intl/intl.dart';
import '../../../../core/utils/clipboard_helper.dart';
import '../../../../core/utils/uuid.dart';
import '../../../../core/errors/failures.dart';
import '../../../finance/domain/repositories/finance_repository.dart';
import '../../../finance/domain/services/pending_payment.dart';
import '../../../finance/presentation/cubit/finance_state.dart';
import '../../domain/services/boleto_code.dart';
import '../../../finance/domain/services/expense_launch_defaults.dart';
import '../../../finance/domain/services/expense_payment_split.dart';
import '../../../../core/widgets/money_input_field.dart';
import 'dart:async' show Timer, unawaited;
import 'dart:io' show Platform;
import 'dart:typed_data' show Uint8List;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../../admin/presentation/cubit/account_access_cubit.dart';
import '../../../finance/domain/services/receipt_attachment_service.dart';
import '../../../finance/presentation/widgets/receipt_attachment_viewer.dart';
import '../../data/capture_background_queue.dart';
import '../../data/capture_draft_store.dart';
import '../../domain/entities/capture_proposal.dart';
import '../../domain/services/capture_draft_codec.dart';
import '../../domain/services/boleto_parser.dart';
import '../../domain/services/capture_service.dart';
import '../../domain/services/personal_card_purchase.dart';
import '../../../reconciliation/domain/repositories/import_repository.dart';
import '../../../reconciliation/domain/services/installment_purchase.dart';
import '../utils/camera_release.dart';
import '../../../finance/presentation/cubit/finance_cubit.dart';
import '../../../finance/domain/entities/category.dart';
import '../../../finance/domain/entities/house_expense.dart';
import '../../../finance/domain/entities/house_expense_item.dart';
import '../../../finance/domain/entities/payment_method.dart';
import '../../../finance/domain/entities/split_rule.dart';
import '../../../../core/widgets/save_feedback.dart';
import '../../../support/domain/entities/help_topic.dart';
import '../../../support/presentation/widgets/help_tip.dart';

class SmartScannerPage extends StatefulWidget {
  final void Function(CaptureProposal proposal)? onProposalReady;

  /// Abre direto na revisão desta proposta (usado nos testes).
  @visibleForTesting
  final CaptureProposal? initialProposal;

  const SmartScannerPage({
    super.key,
    this.onProposalReady,
    this.initialProposal,
  });

  static Future<void> show(BuildContext context) {
    return showAdaptiveModal(
      context: context,
      maxWidth: 620,
      child: const SmartScannerPage(),
    );
  }

  @override
  State<SmartScannerPage> createState() => _SmartScannerPageState();
}

class _SmartScannerPageState extends State<SmartScannerPage>
    with WidgetsBindingObserver {
  final _barcodeController = TextEditingController();
  int _activeTabIndex = 0; // 0 = Câmera/Captura, 1 = Digitar Linha do Boleto
  CaptureProposal? _currentProposal;
  bool _isProcessing = false;
  String _processingMessage = 'Processando documento...';
  bool _isSubmitting = false;
  String? _selectedPaymentMethodId;
  // Nota paga com mais de um meio: os outros meios e valores, editados à mão
  // na revisão. O meio principal leva o resto da nota.
  final List<_ScanPaymentPart> _extraPayments = [];
  // Título e categoria editados na revisão; voltam ao sugerido a cada documento lido
  final _titleController = TextEditingController();
  // Valor editado direto no campo da revisão (sem modal secundário)
  final _amountController = TextEditingController();
  int _originalAmountCents = 0;
  List<InvoiceItemDraft> _originalItems = const [];
  String? _selectedCategoryId;
  String? _reviewedProposalId;
  String _initialProposalTitle = '';

  // Boleto: vencimento, se já foi pago e a conta já prevista no app
  DateTime? _dueDate;
  // Boleto nasce a pagar; nota e cupom, já pagos (os dois podem ser trocados)
  bool _alreadyPaid = false;

  /// Boleto de conta do mês (luz, água, condomínio...): já entra como conta
  /// recorrente, que se repete todo mês no dia deste vencimento.
  bool _markRecurring = false;
  bool _recurringVariable = true;

  /// Nota e cupom: dia da compra (já paga) ou do vencimento (a pagar).
  DateTime _documentDate = clock.now();
  DateTime _paidOn = clock.now();
  List<HouseExpense> _knownBills = const [];
  HouseExpense? _useKnownBill;
  bool _knownBillDismissed = false;

  /// Fatura de cartão em aberto que parece ser a deste boleto: o código vai
  /// para a fatura, sem lançar despesa.
  List<CardInvoiceEntry> _knownInvoices = const [];
  CardInvoiceEntry? _useInvoice;
  bool _invoiceDismissed = false;
  ReceiptAttachmentFile? _scannedAttachmentFile;
  CaptureDraft? _savedDraft;
  Timer? _draftTimer;
  bool _suppressDraftSave = false;

  MobileScannerController? _scannerController;
  bool _isCameraActive = false;

  /// Celular: câmera traseira, a que lê nota e boleto. Trocada só pelo botão.
  CameraFacing _cameraFacing = CameraFacing.back;

  /// Câmera ligando, desligando ou trocando: as próximas ordens esperam.
  Future<void> _cameraWork = Future.value();
  bool _isClosing = false;

  /// Câmera ligada por esta tela. Não confia no estado da biblioteca, que na
  /// web às vezes marca parada com a câmera ainda ligada.
  bool _cameraOn = false;
  bool _isInBackground = false;

  /// QR que a Sefaz não entregou e o aviso que pede a foto do cupom.
  String? _failedQrUrl;
  bool _askingForPhoto = false;

  /// A câmera só fica ligada enquanto o visor está na tela.
  bool get _wantsCamera =>
      !_isClosing &&
      !_isInBackground &&
      mounted &&
      _activeTabIndex == 0 &&
      _currentProposal == null &&
      !_isProcessing &&
      !_askingForPhoto;

  bool get _isLiveCameraSupported {
    if (kIsWeb) return true;
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentProposal = widget.initialProposal;
    _titleController.addListener(_onTitleControllerChanged);
    if (sl.isRegistered<CaptureBackgroundQueue>()) {
      final bgQueue = sl<CaptureBackgroundQueue>();
      bgQueue.isEditingInForeground = _currentProposal != null;
      bgQueue.state.addListener(_onBackgroundQueueChanged);
      if (bgQueue.state.value.status == BackgroundCaptureStatus.ready &&
          _currentProposal == null) {
        bgQueue.acknowledge();
      }
    }
    if (_currentProposal == null) {
      _loadSavedDraft();
    }
    if (_isLiveCameraSupported) {
      _initCamera();
    }
  }

  void _onTitleControllerChanged() {
    if (_suppressDraftSave || _currentProposal == null) return;
    _scheduleDraftSave();
  }

  CaptureDraft? _buildCurrentDraft() {
    final proposal = _currentProposal;
    if (proposal == null) return null;
    return CaptureDraft(
      savedAt: clock.now(),
      proposal: proposal,
      titleText: _titleController.text,
      amountText: _amountController.text,
      originalAmountCents: _originalAmountCents,
      originalItems: _originalItems,
      selectedCategoryId: _selectedCategoryId,
      selectedPaymentMethodId: _selectedPaymentMethodId,
      dueDate: _dueDate,
      alreadyPaid: _alreadyPaid,
      markRecurring: _markRecurring,
      recurringVariable: _recurringVariable,
      documentDate: _documentDate,
      paidOn: _paidOn,
      attachmentFile: _scannedAttachmentFile,
    );
  }

  void _scheduleDraftSave() {
    if (_suppressDraftSave || _currentProposal == null || widget.initialProposal != null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), _saveDraftNow);
  }

  void _saveDraftNow() {
    _draftTimer?.cancel();
    if (_suppressDraftSave || widget.initialProposal != null) return;
    final draft = _buildCurrentDraft();
    if (draft == null || !sl.isRegistered<CaptureDraftStore>()) return;
    unawaited(sl<CaptureDraftStore>().save(draft));
  }

  Future<void> _loadSavedDraft() async {
    if (!sl.isRegistered<CaptureDraftStore>()) return;
    final draft = await sl<CaptureDraftStore>().load();
    if (!mounted || _currentProposal != null) return;
    setState(() => _savedDraft = draft);
  }

  Future<void> _resumeSavedDraft() async {
    final draft = _savedDraft;
    if (draft == null) return;
    _suppressDraftSave = true;
    final proposal = draft.proposal;
    final isBoleto = proposal.documentType == DocumentType.boleto;
    setState(() {
      _savedDraft = null;
      _currentProposal = proposal;
      _reviewedProposalId = proposal.id;
      _initialProposalTitle = proposal.title;
      _titleController.text = draft.titleText;
      _amountController.text = draft.amountText;
      _originalAmountCents = draft.originalAmountCents;
      _originalItems = draft.originalItems;
      _selectedCategoryId = draft.selectedCategoryId;
      _selectedPaymentMethodId = draft.selectedPaymentMethodId;
      _dueDate = draft.dueDate;
      _alreadyPaid = draft.alreadyPaid;
      _markRecurring = isBoleto && draft.markRecurring;
      _recurringVariable = draft.recurringVariable;
      _documentDate = draft.documentDate;
      _paidOn = draft.paidOn;
      _scannedAttachmentFile = draft.attachmentFile;
      _knownBills = const [];
      _useKnownBill = null;
      _knownBillDismissed = false;
      _knownInvoices = const [];
      _useInvoice = null;
      _invoiceDismissed = false;
    });
    _suppressDraftSave = false;
    if (isBoleto && _dueDate != null) {
      await _lookForKnownBill(proposal);
    }
  }

  Future<void> _discardSavedDraft() async {
    _draftTimer?.cancel();
    setState(() => _savedDraft = null);
    if (sl.isRegistered<CaptureDraftStore>()) {
      unawaited(sl<CaptureDraftStore>().clear());
    }
  }

  void _clearDraftStore() {
    _draftTimer?.cancel();
    _savedDraft = null;
    if (sl.isRegistered<CaptureDraftStore>()) {
      unawaited(sl<CaptureDraftStore>().clear());
    }
    if (sl.isRegistered<CaptureBackgroundQueue>()) {
      sl<CaptureBackgroundQueue>().cancel(keepPending: false);
    }
  }

  void _onBackgroundQueueChanged() {
    if (!mounted || !sl.isRegistered<CaptureBackgroundQueue>()) return;
    final bgQueue = sl<CaptureBackgroundQueue>();
    if (bgQueue.state.value.status == BackgroundCaptureStatus.ready &&
        _currentProposal == null) {
      bgQueue.acknowledge();
      _loadSavedDraft();
      return;
    }
    setState(() {});
  }

  /// RN17: aplica a leitura tardia da IA apenas nos campos que continuam em
  /// branco ou com o valor inicial padrão, sem sobrescrever o que a pessoa já
  /// digitou manualmente.
  void _applyLateAiDraft(CaptureProposal aiProposal) {
    final current = _currentProposal;
    if (current == null) return;

    final typedTitle = _titleController.text.trim();
    final shouldFillTitle =
        typedTitle.isEmpty || typedTitle == _initialProposalTitle;
    if (shouldFillTitle && aiProposal.title.trim().isNotEmpty) {
      _titleController.text = aiProposal.title;
      _initialProposalTitle = aiProposal.title;
    }

    var mergedAmount = current.totalAmount;
    var mergedItems = current.items;

    if (current.items.isEmpty && aiProposal.items.isNotEmpty) {
      _originalItems = aiProposal.items;
      final aiItemsSum = aiProposal.items.fold<int>(
        0,
        (sum, i) => sum + i.totalPrice.cents,
      );
      _originalAmountCents = aiItemsSum > 0
          ? aiItemsSum
          : aiProposal.totalAmount.cents;

      if (current.totalAmount.cents > 0) {
        final distributed = BoletoParser.distributeCentsProportionally(
          current.totalAmount.cents,
          aiProposal.items.map((i) => i.totalPrice.cents).toList(),
        );
        mergedItems = [
          for (int i = 0; i < aiProposal.items.length; i++)
            aiProposal.items[i].copyWith(
              unitPrice: Money(distributed[i]),
              totalPrice: Money(distributed[i]),
            ),
        ];
      } else {
        mergedItems = aiProposal.items;
      }
    }

    if (current.totalAmount.cents <= 0 && aiProposal.totalAmount.cents > 0) {
      mergedAmount = aiProposal.totalAmount;
      _amountController.text = (aiProposal.totalAmount.cents / 100)
          .toStringAsFixed(2);
      if (_originalAmountCents <= 0) {
        _originalAmountCents = aiProposal.totalAmount.cents;
      }
    }

    setState(() {
      _dueDate ??= aiProposal.dueDate;
      _currentProposal = current.copyWith(
        title: shouldFillTitle && aiProposal.title.trim().isNotEmpty
            ? aiProposal.title
            : current.title,
        totalAmount: mergedAmount,
        items: mergedItems,
        dueDate: _dueDate ?? current.dueDate,
        rawCode: (current.rawCode == null || current.rawCode!.isEmpty)
            ? aiProposal.rawCode
            : current.rawCode,
        merchantOrBeneficiary:
            current.merchantOrBeneficiary ?? aiProposal.merchantOrBeneficiary,
      );
    });
    _saveDraftNow();
  }

  /// Cria o controle da câmera. Quem liga e desliga é [_syncCamera], depois
  /// de o visor entrar na tela; assim a câmera não fica ligada sem visor.
  void _initCamera() {
    watchBrowserCamera();
    final old = _scannerController;
    _scannerController = MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: _cameraFacing,
    );
    if (old != null) _queueCamera(() => _releaseCamera(old));
    setState(() => _isCameraActive = true);
  }

  /// Uma ordem de câmera por vez: ligar no meio de um desligar trava o
  /// navegador e deixa a câmera presa ligada.
  void _queueCamera(Future<void> Function() work) {
    _cameraWork = _cameraWork.then((_) => work()).catchError((_) {});
  }

  Future<void> _stopCamera(MobileScannerController controller) async {
    _cameraOn = false;
    try {
      await controller.stop();
    } finally {
      releaseBrowserCamera();
    }
  }

  Future<void> _releaseCamera(MobileScannerController controller) async {
    try {
      await _stopCamera(controller);
    } catch (_) {}
    await controller.dispose();
    releaseBrowserCamera();
  }

  /// Liga a câmera quando o visor aparece e desliga quando some (revisão,
  /// linha digitável, processando ou tela fechada).
  void _syncCamera() {
    final controller = _scannerController;
    if (controller == null) return;
    _queueCamera(() async {
      if (!identical(controller, _scannerController)) return;
      if (_wantsCamera && !_cameraOn) {
        try {
          await controller.start(cameraDirection: _cameraFacing);
          _cameraOn = true;
        } catch (_) {
          if (mounted) setState(() => _isCameraActive = false);
        }
        // Visor fechado enquanto a câmera ligava: desliga já
        if (!_wantsCamera) await _stopCamera(controller);
      } else if (!_wantsCamera && _cameraOn) {
        await _stopCamera(controller);
      }
    });
  }

  /// Troca frontal/traseira pela direção guardada aqui: no Safari a câmera
  /// não informa a direção e a troca automática da biblioteca não funciona.
  void _switchCamera() {
    final controller = _scannerController;
    if (controller == null) return;
    _cameraFacing = _cameraFacing == CameraFacing.back
        ? CameraFacing.front
        : CameraFacing.back;
    _queueCamera(() async {
      if (!identical(controller, _scannerController) || !_wantsCamera) return;
      await _stopCamera(controller);
      try {
        await controller.start(cameraDirection: _cameraFacing);
        _cameraOn = true;
      } catch (_) {
        // Aparelho sem a outra câmera: volta para a que funcionava
        _cameraFacing = _cameraFacing == CameraFacing.back
            ? CameraFacing.front
            : CameraFacing.back;
        await controller.start(cameraDirection: _cameraFacing);
        _cameraOn = true;
      }
      if (!_wantsCamera) await _stopCamera(controller);
    });
  }

  /// App ou aba do site em segundo plano: a câmera desliga e volta ao retornar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isInBackground =
        state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    _syncCamera();
  }

  @override
  void dispose() {
    if (sl.isRegistered<CaptureBackgroundQueue>()) {
      final bgQueue = sl<CaptureBackgroundQueue>();
      bgQueue.state.removeListener(_onBackgroundQueueChanged);
      bgQueue.isEditingInForeground = false;
    }
    if (_currentProposal != null && !_isSubmitting) {
      _saveDraftNow();
    }
    _clearExtraPayments();
    _draftTimer?.cancel();
    _titleController.removeListener(_onTitleControllerChanged);
    _barcodeController.dispose();
    _titleController.dispose();
    _amountController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _isClosing = true;
    final controller = _scannerController;
    _scannerController = null;
    if (controller != null) _queueCamera(() => _releaseCamera(controller));
    super.dispose();
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_currentProposal != null || _isProcessing || _askingForPhoto) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        if (raw.startsWith('http')) {
          // QR que a Sefaz já não entregou: não consulta de novo a cada quadro
          if (raw != _failedQrUrl) _lookupNfce(raw);
          break;
        } else if (const {
          44,
          47,
          48,
        }.contains(BoletoCodeReader.digitsOf(raw).length)) {
          final proposal = _proposalFromCode(raw, quiet: true);
          if (proposal != null) {
            setState(() {
              _currentProposal = proposal;
            });
            break;
          }
        }
      }
    }
  }

  /// QR da NFC-e lido ao vivo: busca loja, itens e total na Sefaz. Nota de
  /// estado sem consulta (SC) abre a câmera direto, sem aviso; se a Sefaz de
  /// outro estado não entregar, pede a foto do cupom para a IA.
  Future<void> _lookupNfce(String url) async {
    if (CaptureService.photoOnlyState(url) != null &&
        !sl<AuthRepository>().isDemoMode) {
      // O mesmo QR na frente da câmera não abre a foto de novo ao voltar
      _failedQrUrl = url;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 3),
          content: Text(
            'Fotografe o cupom inteiro: a IA lê a loja, os itens e os valores.',
          ),
        ),
      );
      await _pickImage(ImageSource.camera, trySefaz: false);
      return;
    }

    setState(() {
      _isProcessing = true;
      _processingMessage = 'Consultando a nota na Sefaz...';
    });

    CaptureProposal? proposal;
    NfceLookupError? failure;
    if (sl<AuthRepository>().isDemoMode) {
      failure = const NfceLookupError(
        NfceLookupReason.other,
        'No modo demonstração a nota não é consultada na Sefaz.',
      );
    } else {
      try {
        proposal = await sl<CaptureService>().lookupNfce(url);
      } on NfceLookupError catch (e) {
        failure = e;
      } catch (_) {
        failure = NfceLookupError.of(NfceLookupReason.unavailable);
      }
    }
    if (!mounted) return;

    if (proposal != null) {
      setState(() {
        _currentProposal = proposal;
        _isProcessing = false;
      });
      return;
    }

    setState(() {
      _isProcessing = false;
      _failedQrUrl = url;
      _askingForPhoto = true;
    });
    final choice = await showDialog<_QrFallback>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('A Sefaz não entregou a nota'),
        content: Text(
          '${failure?.message}\n\nTire uma foto do cupom: a IA lê a loja, os itens e os valores.',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _QrFallback.typeValue),
            child: const Text('Digitar valor'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, _QrFallback.photo),
            icon: const Icon(Icons.photo_camera_rounded, size: 18),
            label: const Text('Tirar foto'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _askingForPhoto = false);

    switch (choice) {
      case _QrFallback.photo:
        // A Sefaz já recusou esta nota: a foto vai direto para a IA
        await _pickImage(ImageSource.camera, trySefaz: false);
      case _QrFallback.typeValue:
        setState(() => _currentProposal = BoletoParser.parseNfceQrCodeUrl(url));
      case null:
        break;
    }
  }

  /// Foto lida no aparelho antes da IA: código de barras do boleto vira a
  /// proposta na hora (sem IA e sem internet); QR da NFC-e tenta a nota na
  /// Sefaz. Nulo quando a foto não tem código que resolva ou a Sefaz não
  /// entregou; aí a IA lê a foto. Na web não há leitura de código em foto.
  Future<({CaptureProposal? proposal, String? failure})> _codesFromPhoto(
    String path,
  ) async {
    final controller = _scannerController;
    if (kIsWeb || controller == null || sl<AuthRepository>().isDemoMode) {
      return (proposal: null, failure: null);
    }

    // Só o QR da Sefaz: outro QR do cupom (propaganda, Pix) fica para a IA
    String? url;
    try {
      final capture = await controller.analyzeImage(
        path,
        formats: const [
          BarcodeFormat.qrCode,
          BarcodeFormat.itf14,
          BarcodeFormat.itf2of5,
        ],
      );
      for (final barcode in capture?.barcodes ?? const <Barcode>[]) {
        final raw = barcode.rawValue?.trim();
        if (raw == null || raw.isEmpty) continue;
        // Código de barras do boleto (44 dígitos) que confere: não precisa de IA
        if (BoletoCodeReader.digitsOf(raw).length == 44 && !raw.startsWith('http')) {
          try {
            return (proposal: CaptureService.proposalFromBoletoCode(raw), failure: null);
          } on BoletoCodeError {
            continue;
          }
        }
        final host = Uri.tryParse(raw)?.host.toLowerCase() ?? '';
        if (host.endsWith('.gov.br')) {
          url = raw;
          break;
        }
      }
    } catch (_) {}
    // Nota de SC: a IA lê a foto, sem aviso (é o caminho normal desse estado)
    if (url == null || CaptureService.photoOnlyState(url) != null)
      return (proposal: null, failure: null);

    if (mounted)
      setState(() => _processingMessage = 'Consultando a nota na Sefaz...');
    try {
      // A foto já está pronta para a IA: não espera muito pela Sefaz
      final proposal = await sl<CaptureService>()
          .lookupNfce(url)
          .timeout(const Duration(seconds: 10));
      return (proposal: proposal, failure: null);
    } on NfceLookupError catch (e) {
      return (proposal: null, failure: e.message);
    } catch (_) {
      // Inclui o tempo esgotado
      return (
        proposal: null,
        failure: NfceLookupError.of(NfceLookupReason.unavailable).message,
      );
    }
  }

  Future<void> _pickImage(ImageSource source, {bool trySefaz = true}) async {
    try {
      final picker = ImagePicker();
      // Lado maior em 2048 px: lê igual, ocupa menos e cabe guardado no
      // aparelho para a leitura sem internet
      final image = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 2048,
        maxHeight: 2048,
      );
      if (image == null) return;

      setState(() {
        _isProcessing = true;
        _processingMessage = trySefaz
            ? 'Procurando o código do boleto ou o QR da nota...'
            : 'Auditando imagem com inteligência artificial...';
      });

      final fromQr = trySefaz
          ? await _codesFromPhoto(image.path)
          : (proposal: null, failure: null);
      if (fromQr.proposal != null) {
        final bytes = await image.readAsBytes();
        _scannedAttachmentFile = ReceiptAttachmentFile(
          name: image.name,
          bytes: bytes,
          sizeBytes: bytes.length,
          contentType: image.mimeType ?? 'image/jpeg',
        );
        if (mounted) {
          setState(() {
            _currentProposal = fromQr.proposal;
            _isProcessing = false;
          });
        }
        return;
      }

      if (mounted)
        setState(
          () => _processingMessage =
              'Auditando imagem com inteligência artificial...',
        );
      final bytes = await image.readAsBytes();
      _scannedAttachmentFile = ReceiptAttachmentFile(
        name: image.name,
        bytes: bytes,
        sizeBytes: bytes.length,
        contentType: image.mimeType ?? 'image/jpeg',
      );
      final proposal = await _readDocument(
        bytes: bytes,
        fileName: image.name,
        mimeType: image.mimeType ?? 'image/jpeg',
      );

      if (mounted) {
        setState(() {
          _currentProposal = proposal;
          _isProcessing = false;
        });
        if (fromQr.failure != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${fromQr.failure} A IA leu a foto; confira os dados antes de lançar.',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.debtRed,
            content: Text('Erro ao carregar foto: $e'),
          ),
        );
      }
    }
  }

  /// Lê o documento com a IA. Em limite por minuto ou instabilidade, espera e
  /// tenta de novo (o arquivo fica guardado aqui, nada se perde). Em cota
  /// diária, ou depois de 3 esperas, oferece preencher à mão. Nulo quando a
  /// pessoa cancela.
  Future<CaptureProposal?> _readDocument({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    var waits = 0;
    while (true) {
      try {
        return await sl<CaptureService>().processDocumentFile(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
        );
      } on CaptureAiError catch (e) {
        if (!mounted) return null;
        final choice = await showDialog<_AiRetryChoice>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _AiRetryDialog(
            error: e,
            // Sem internet não adianta contar segundos: guarda e lê quando voltar
            autoRetry: e.canRetry && e.scope != CaptureAiScope.offline && waits < 3,
          ),
        );
        if (!mounted) return null;
        switch (choice) {
          case _AiRetryChoice.retry:
            waits++;
            setState(() => _processingMessage = 'Tentando ler de novo...');
          case _AiRetryChoice.background:
            if (sl.isRegistered<CaptureBackgroundQueue>()) {
              sl<CaptureBackgroundQueue>().enqueue(
                bytes: bytes,
                fileName: fileName,
                mimeType: mimeType,
                initialDelaySeconds: e.retryAfterSeconds ?? 30,
              );
            }
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    e.scope == CaptureAiScope.offline
                        ? 'Sua foto está guardada. Vamos ler quando a internet voltar e avisar quando estiver pronta.'
                        : 'Vamos avisar quando a leitura ficar pronta. Sua foto está guardada.',
                  ),
                ),
              );
              Navigator.pop(context);
            }
            return null;
          case _AiRetryChoice.manual:
            if (e.canRetry && sl.isRegistered<CaptureBackgroundQueue>()) {
              sl<CaptureBackgroundQueue>().enqueue(
                bytes: bytes,
                fileName: fileName,
                mimeType: mimeType,
                initialDelaySeconds: e.retryAfterSeconds ?? 30,
              );
            }
            return CaptureService.manualProposal(fileName);
          case null:
            return null;
        }
      }
    }
  }

  Future<void> _pickPdfOrDocument() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
      );
      if (files.isEmpty) return;

      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;

      setState(() {
        _isProcessing = true;
        _processingMessage = 'Extraindo dados do documento PDF...';
      });

      final isPdf = file.name.toLowerCase().endsWith('.pdf');
      _scannedAttachmentFile = ReceiptAttachmentFile(
        name: file.name,
        bytes: bytes,
        sizeBytes: bytes.length,
        contentType: isPdf ? 'application/pdf' : 'image/jpeg',
      );
      final proposal = await _readDocument(
        bytes: bytes,
        fileName: file.name,
        mimeType: isPdf ? 'application/pdf' : 'image/jpeg',
      );

      if (mounted) {
        setState(() {
          _currentProposal = proposal;
          _isProcessing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.debtRed,
            content: Text('Erro ao carregar arquivo: $e'),
          ),
        );
      }
    }
  }

  void _simulateNfceScan() {
    final proposal = BoletoParser.demoNfceProposal();
    setState(() {
      _currentProposal = proposal;
    });
  }

  void _processManualBoleto() {
    final line = _barcodeController.text.trim();
    if (line.isEmpty) return;

    final proposal = _proposalFromCode(line);
    if (proposal != null) {
      setState(() {
        _currentProposal = proposal;
      });
    }
  }

  /// Boleto a partir do código (lido pela câmera, digitado ou colado). Código
  /// com número errado não vira proposta: o usuário é avisado.
  CaptureProposal? _proposalFromCode(String raw, {bool quiet = false}) {
    try {
      return CaptureService.proposalFromBoletoCode(raw);
    } on BoletoCodeError catch (e) {
      if (!quiet && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.debtRed,
            content: Text(e.message),
          ),
        );
      }
      return null;
    }
  }

  /// Procura a conta já prevista no app (ex.: a internet recorrente) que
  /// parece ser este boleto.
  Future<void> _lookForKnownBill(CaptureProposal proposal) async {
    final dueDate = _dueDate;
    if (dueDate == null || proposal.documentType != DocumentType.boleto) {
      setState(() {
        _knownBills = const [];
        _useKnownBill = null;
        _knownInvoices = const [];
        _useInvoice = null;
      });
      return;
    }
    final financeCubit = context.read<FinanceCubit>();
    final cycle = financeCubit.cycleSchedule.cycleFor(dueDate);
    var expenses = financeCubit.state.expenses;
    try {
      expenses = [
        ...expenses,
        ...await sl<FinanceRepository>().getExpensesForCycle(cycle),
      ];
    } catch (_) {}
    if (!mounted || _currentProposal?.id != proposal.id) return;
    final unique = {for (final e in expenses) e.id: e}.values.toList();
    final found = knownBillsFor(
      unique,
      dueDate: dueDate,
      amount: proposal.totalAmount,
      barcode: proposal.rawCode,
      paymentMethods: financeCubit.state.paymentMethods,
    );
    final invoices = knownInvoicesFor(
      unique,
      dueDate: dueDate,
      amount: proposal.totalAmount,
      paymentMethods: financeCubit.state.paymentMethods,
    );
    setState(() {
      _knownBills = found;
      if (_useKnownBill != null && !found.any((e) => e.id == _useKnownBill!.id))
        _useKnownBill = null;
      _knownInvoices = invoices;
      if (_useInvoice != null &&
          !invoices.any((i) => i.key == _useInvoice!.key))
        _useInvoice = null;
    });
  }

  Future<void> _pickDueDate(CaptureProposal proposal) async {
    final initial = _dueDate ?? clock.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(
        [
          initial.year - 5,
          clock.now().year - 10,
          2015,
        ].reduce((a, b) => a < b ? a : b),
        1,
        1,
      ),
      lastDate: DateTime(
        [
          initial.year + 5,
          clock.now().year + 10,
          2035,
        ].reduce((a, b) => a > b ? a : b),
        12,
        31,
      ),
      helpText: 'Vencimento do boleto',
    );
    if (picked == null || !mounted) return;
    setState(() => _dueDate = picked);
    _scheduleDraftSave();
    await _lookForKnownBill(proposal);
  }

  /// Itens da revisão viram sub-itens da despesa (boleto de condomínio com
  /// demonstrativo): item pessoal fica com o morador escolhido (ou quem lançou).
  List<HouseExpenseItem> _expenseItemsOf(
    CaptureProposal proposal, {
    required String expenseId,
    required String? categoryId,
    required String payerId,
  }) {
    final stamp = clock.now().millisecondsSinceEpoch;
    return [
      for (final item in proposal.items)
        () {
          final responsible = item.isPersonal
              ? (item.assignedMemberId ?? payerId)
              : null;
          return HouseExpenseItem(
            id: 'item_${stamp}_${item.id}',
            expenseId: expenseId,
            title: item.name,
            amount: item.totalPrice,
            categoryId: categoryId,
            responsibleMemberId: responsible,
            splitRule: responsible != null
                ? SplitRule.singleResponsible(responsible)
                : null,
          );
        }(),
    ];
  }

  Future<void> _pickPaidOn() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paidOn,
      firstDate: DateTime(
        [
          _paidOn.year - 5,
          clock.now().year - 10,
          2015,
        ].reduce((a, b) => a < b ? a : b),
        1,
        1,
      ),
      lastDate: DateTime(
        [
          _paidOn.year + 2,
          clock.now().year + 2,
          2035,
        ].reduce((a, b) => a > b ? a : b),
        12,
        31,
      ),
      helpText: 'Dia do pagamento',
    );
    if (picked != null && mounted) {
      setState(
        () => _paidOn = DateTime(picked.year, picked.month, picked.day, 12),
      );
      _scheduleDraftSave();
    }
  }

  /// Boleto: nasce como conta a pagar (ou já paga, com o meio escolhido), com
  /// o vencimento e o código. Conta já prevista é atualizada em vez de duplicada.
  Future<void> _confirmBoleto(CaptureProposal proposal) async {
    final financeCubit = context.read<FinanceCubit>();
    final invoice = _useInvoice;
    if (invoice != null) {
      // Boleto da fatura: o código fica guardado nela, as compras já estão lá
      final ok = await financeCubit.saveCardInvoiceCode(
        paymentMethodId: invoice.card.id,
        invoiceDueDate: invoice.dueDate,
        barcode: proposal.rawCode,
      );
      if (!ok)
        throw financeCubit.state.errorMessage ??
            'Não foi possível guardar o código da fatura.';
      widget.onProposalReady?.call(proposal);
      return;
    }
    final state = financeCubit.state;
    final dueDate = _dueDate!;
    final dueAt = DateTime(dueDate.year, dueDate.month, dueDate.day, 12);
    final method =
        state.paymentMethods
            .where((p) => p.id == _selectedPaymentMethodId)
            .firstOrNull ??
        ExpenseLaunchDefaults.houseAccount(state.paymentMethods) ??
        state.paymentMethods.firstOrNull;
    final typedTitle = _titleController.text.trim();

    final known = _useKnownBill;
    HouseExpense pending;
    if (known != null) {
      pending = known.copyWith(
        amount: proposal.totalAmount,
        date: dueAt,
        dueDate: dueAt,
        barcode: proposal.rawCode,
        // Demonstrativo lido (condomínio): os itens deste mês substituem os anteriores
        items: proposal.items.isEmpty
            ? null
            : _expenseItemsOf(
                proposal,
                expenseId: known.id,
                categoryId: known.categoryId,
                payerId: known.paidByMemberId,
              ),
      );
    } else {
      final categoryId =
          state.categories.any((c) => c.id == _selectedCategoryId)
          ? _selectedCategoryId!
          : (_suggestedCategoryId(proposal, state.categories) ?? '');
      final category = state.categories
          .where((c) => c.id == categoryId)
          .firstOrNull;
      final payer =
          sl<AuthRepository>().currentUser?.id ??
          (state.members.isNotEmpty ? state.members.first.id : 'member_carlos');
      final house = ExpenseLaunchDefaults.houseAccount(state.paymentMethods);
      final newId = generateUuidV4();
      final isPremium =
          sl<AuthRepository>().isDemoMode ||
          (sl<AccountAccessCubit>().state.access?.isPremium ?? false);
      String? attachmentPath;
      if (isPremium && _scannedAttachmentFile != null) {
        try {
          final houseId = sl<AuthRepository>().currentHouse?.id ?? '';
          attachmentPath = await sl<ReceiptAttachmentService>().uploadReceipt(
            houseId: houseId,
            file: _scannedAttachmentFile!,
            expenseId: newId,
          );
        } catch (_) {}
      }
      pending = HouseExpense(
        id: newId,
        title: typedTitle.isNotEmpty ? typedTitle : proposal.title,
        amount: proposal.totalAmount,
        date: dueAt,
        dueDate: dueAt,
        categoryId: categoryId,
        paidByMemberId: payer,
        // A pagar: o meio é escolhido ao pagar; até lá, o da casa
        paymentMethodId: house?.id ?? method?.id ?? '',
        splitRule: ExpenseLaunchDefaults.splitRule(
          category: category,
          members: state.members,
          paidByMemberId: payer,
        ),
        status: ExpenseStatus.pending,
        notes: proposal.merchantOrBeneficiary,
        barcode: proposal.rawCode,
        items: _expenseItemsOf(
          proposal,
          expenseId: newId,
          categoryId: categoryId,
          payerId: payer,
        ),
        attachmentPath: attachmentPath,
        attachmentName: attachmentPath != null
            ? _scannedAttachmentFile?.name
            : null,
        attachmentContentType: attachmentPath != null
            ? _scannedAttachmentFile?.contentType
            : null,
        attachmentSizeBytes: attachmentPath != null
            ? _scannedAttachmentFile?.sizeBytes
            : null,
      );
    }

    // Conta recorrente: este lançamento vira a matriz da série, que se repete
    // todo mês no dia do vencimento (como "Repetir todo mês" no lançamento manual)
    if (_markRecurring && _canMarkRecurring) {
      pending = pending.copyWith(
        isRecurring: true,
        isVariable: _recurringVariable,
        dueDay: dueDate.day,
      );
    }

    final expense = _alreadyPaid
        ? paidWith(
            pending,
            paidOn: _paidOn,
            method: method,
            amount: proposal.totalAmount,
          )
        : pending;
    final ok = known != null
        ? await financeCubit.updateExpense(expense)
        : await financeCubit.addExpense(expense);
    if (!ok) {
      throw ValidationFailure(
        financeCubit.state.errorMessage ?? kSaveFailedMessage,
      );
    }
    widget.onProposalReady?.call(proposal);
  }

  String _formatAttachmentSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Atualiza o valor direto do campo da revisão; se houver itens de rateio,
  /// repassa a diferença proporcionalmente (pro-rata) a partir dos originais.
  void _onAmountChanged(String text) {
    final proposal = _currentProposal;
    if (proposal == null) return;
    final raw = double.tryParse(text.replaceAll(',', '.')) ?? 0.0;
    final newCents = (raw * 100).round();

    var updatedItems = proposal.items;
    if (_originalItems.isNotEmpty && newCents > 0) {
      final distributed = BoletoParser.distributeCentsProportionally(
        newCents,
        _originalItems.map((i) => i.totalPrice.cents).toList(),
      );
      updatedItems = [
        for (int i = 0; i < _originalItems.length; i++)
          _originalItems[i].copyWith(
            unitPrice: Money(distributed[i]),
            totalPrice: Money(distributed[i]),
          ),
      ];
    }

    setState(() {
      _currentProposal = proposal.copyWith(
        totalAmount: Money(newCents),
        items: updatedItems,
      );
    });
    _scheduleDraftSave();
  }

  void _editItemDetails(int idx) {
    final proposal = _currentProposal;
    if (proposal == null || idx >= proposal.items.length) return;
    final item = proposal.items[idx];

    final nameCtrl = TextEditingController(text: item.name);
    final priceCtrl = TextEditingController(
      text: (item.totalPrice.cents / 100).toStringAsFixed(2),
    );
    bool isPersonal = item.isPersonal;
    final members = context.read<FinanceCubit>().state.members;
    final currentUserId = sl<AuthRepository>().currentUser?.id;
    String? assignedMemberId =
        item.assignedMemberId ??
        currentUserId ??
        (members.isNotEmpty ? members.first.id : null);

    showAdaptiveModal(
      context: context,
      maxWidth: 400,
      child: StatefulBuilder(
        builder: (context, setModalState) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Editar Item do Rateio',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nome do Item',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor (R\$)',
                    prefixText: 'R\$ ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    isPersonal
                        ? 'Item Pessoal'
                        : 'Gasto da Casa (Compartilhado)',
                  ),
                  subtitle: Text(
                    isPersonal
                        ? 'Cobrado exclusivamente do responsável'
                        : 'Rateado entre todos os moradores',
                    style: const TextStyle(fontSize: 11),
                  ),
                  value: isPersonal,
                  onChanged: (val) {
                    setModalState(() {
                      isPersonal = val;
                      if (isPersonal &&
                          assignedMemberId == null &&
                          members.isNotEmpty) {
                        assignedMemberId = currentUserId ?? members.first.id;
                      }
                    });
                  },
                ),
                if (isPersonal && members.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: members.any((m) => m.id == assignedMemberId)
                        ? assignedMemberId
                        : members.first.id,
                    decoration: const InputDecoration(
                      labelText: 'Responsável pelo Item Pessoal',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: members.map((m) {
                      return DropdownMenuItem<String>(
                        value: m.id,
                        child: Text(m.name),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() {
                          assignedMemberId = val;
                        });
                      }
                    },
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.debtRed,
                          side: BorderSide(
                            color: AppColors.debtRed.withValues(alpha: 0.5),
                          ),
                        ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Excluir'),
                        onPressed: () {
                          final updatedList = List<InvoiceItemDraft>.from(
                            proposal.items,
                          )..removeAt(idx);
                          final newTotal = updatedList.fold<int>(
                            0,
                            (sum, i) => sum + i.totalPrice.cents,
                          );
                          setState(() {
                            _originalItems = updatedList;
                            _originalAmountCents = newTotal;
                            _amountController.text = newTotal > 0
                                ? (newTotal / 100).toStringAsFixed(2)
                                : '';
                            _currentProposal = proposal.copyWith(
                              items: updatedList,
                              totalAmount: Money(newTotal),
                            );
                          });
                          _scheduleDraftSave();
                          Navigator.pop(context);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          final newName = nameCtrl.text.trim();
                          final rawVal =
                              double.tryParse(
                                priceCtrl.text.replaceAll(',', '.'),
                              ) ??
                              0.0;
                          final newCents = (rawVal * 100).round();

                          final updatedList = List<InvoiceItemDraft>.from(
                            proposal.items,
                          );
                          updatedList[idx] = item.copyWith(
                            name: newName.isNotEmpty ? newName : item.name,
                            unitPrice: Money(newCents),
                            totalPrice: Money(newCents),
                            isPersonal: isPersonal,
                            assignedMemberId: isPersonal
                                ? assignedMemberId
                                : null,
                          );

                          final newTotal = updatedList.fold<int>(
                            0,
                            (sum, i) => sum + i.totalPrice.cents,
                          );
                          setState(() {
                            _originalItems = updatedList;
                            _originalAmountCents = newTotal;
                            _amountController.text = newTotal > 0
                                ? (newTotal / 100).toStringAsFixed(2)
                                : '';
                            _currentProposal = proposal.copyWith(
                              items: updatedList,
                              totalAmount: Money(newTotal),
                            );
                          });
                          _scheduleDraftSave();
                          Navigator.pop(context);
                        },
                        child: const Text('Salvar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _addNewItem() {
    final proposal = _currentProposal;
    if (proposal == null) return;

    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    bool isPersonal = false;
    final members = context.read<FinanceCubit>().state.members;
    final currentUserId = sl<AuthRepository>().currentUser?.id;
    String? assignedMemberId =
        currentUserId ?? (members.isNotEmpty ? members.first.id : null);

    showAdaptiveModal(
      context: context,
      maxWidth: 400,
      child: StatefulBuilder(
        builder: (context, setModalState) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Novo Item no Rateio',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descrição do Item',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor (R\$)',
                    prefixText: 'R\$ ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(isPersonal ? 'Item Pessoal' : 'Gasto da Casa'),
                  value: isPersonal,
                  onChanged: (val) {
                    setModalState(() {
                      isPersonal = val;
                      if (isPersonal &&
                          assignedMemberId == null &&
                          members.isNotEmpty) {
                        assignedMemberId = currentUserId ?? members.first.id;
                      }
                    });
                  },
                ),
                if (isPersonal && members.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: members.any((m) => m.id == assignedMemberId)
                        ? assignedMemberId
                        : members.first.id,
                    decoration: const InputDecoration(
                      labelText: 'Responsável pelo Item Pessoal',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: members.map((m) {
                      return DropdownMenuItem<String>(
                        value: m.id,
                        child: Text(m.name),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() {
                          assignedMemberId = val;
                        });
                      }
                    },
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final rawVal =
                        double.tryParse(priceCtrl.text.replaceAll(',', '.')) ??
                        0.0;
                    final cents = (rawVal * 100).round();
                    if (name.isEmpty || cents <= 0) return;

                    final newItem = InvoiceItemDraft(
                      id: 'item_${clock.now().millisecondsSinceEpoch}',
                      name: name,
                      unitPrice: Money(cents),
                      totalPrice: Money(cents),
                      isPersonal: isPersonal,
                      assignedMemberId: isPersonal ? assignedMemberId : null,
                    );

                    final updatedList = List<InvoiceItemDraft>.from(
                      proposal.items,
                    )..add(newItem);
                    final newTotal = updatedList.fold<int>(
                      0,
                      (sum, i) => sum + i.totalPrice.cents,
                    );
                    setState(() {
                      _originalItems = updatedList;
                      _originalAmountCents = newTotal;
                      _amountController.text = newTotal > 0
                          ? (newTotal / 100).toStringAsFixed(2)
                          : '';
                      _currentProposal = proposal.copyWith(
                        items: updatedList,
                        totalAmount: Money(newTotal),
                      );
                    });
                    _scheduleDraftSave();
                    Navigator.pop(context);
                  },
                  child: const Text('Adicionar Item'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Boleto cai em "Contas" e nota em "Mercado"; sem categoria parecida, a primeira da casa.
  String? _suggestedCategoryId(
    CaptureProposal proposal,
    List<ExpenseCategory> categories,
  ) {
    if (categories.isEmpty) return null;
    final keyword = proposal.documentType == DocumentType.boleto
        ? 'conta'
        : 'mercado';
    final found = categories
        .where((c) => c.name.toLowerCase().contains(keyword))
        .firstOrNull;
    return (found ?? categories.first).id;
  }

  Future<void> _confirmProposal() async {
    if (_currentProposal == null || _isSubmitting) return;
    final proposal = _currentProposal!;

    setState(() {
      _isSubmitting = true;
    });

    if (proposal.documentType == DocumentType.boleto) {
      final recurringNote = _markRecurring && _canMarkRecurring
          ? ' Repete todo mês no dia ${_dueDate!.day}.'
          : '';
      try {
        await _confirmBoleto(proposal);
        if (!mounted) return;
        final financeState = context.read<FinanceCubit>().state;
        if (financeState.status == FinanceStatus.failure &&
            financeState.errorMessage != null) {
          throw financeState.errorMessage!;
        }
        _clearDraftStore();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.creditGreen,
            content: Text(
              _useInvoice != null
                  ? 'Código guardado na fatura ${_useInvoice!.card.name} que vence em '
                        '${DateFormat('dd/MM').format(_useInvoice!.dueDate)}.'
                  : _alreadyPaid
                  ? 'Boleto lançado como pago (${proposal.totalAmount.format()}).$recurringNote'
                  : 'Boleto lançado como conta a pagar, vence em ${DateFormat('dd/MM').format(_dueDate!)}.$recurringNote',
            ),
          ),
        );
      } catch (err) {
        if (mounted) {
          setState(() => _isSubmitting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.debtRed,
              content: Text('Erro ao lançar o boleto: $err'),
            ),
          );
        }
      }
      return;
    }

    try {
      final financeCubit = context.read<FinanceCubit>();
      final state = financeCubit.state;
      final currentUserId = sl<AuthRepository>().currentUser?.id;
      final isPayable = !_alreadyPaid;
      // A pagar: o meio é escolhido ao pagar; até lá, o da casa
      final selectedPm = isPayable
          ? (ExpenseLaunchDefaults.houseAccount(state.paymentMethods) ??
                state.paymentMethods.firstOrNull)
          : state.paymentMethods
                    .where((p) => p.id == _selectedPaymentMethodId)
                    .firstOrNull ??
                state.paymentMethods.firstOrNull;
      // Meio de pagamento pessoal: quem pagou é o dono dele e a Casa reembolsa
      final paidByMemberId =
          (isPayable ? null : selectedPm?.ownerMemberId) ??
          currentUserId ??
          (state.members.isNotEmpty ? state.members.first.id : 'member_carlos');
      final paidOutOfPocket =
          !isPayable &&
          selectedPm != null &&
          selectedPm.ownerMemberId != null &&
          selectedPm.id != 'pm_caixa';

      // 1. Categoria escolhida na revisão; sem escolha, a sugerida pelo tipo do documento
      final matchedCategoryId =
          state.categories.any((c) => c.id == _selectedCategoryId)
          ? _selectedCategoryId
          : _suggestedCategoryId(proposal, state.categories);
      final typedTitle = _titleController.text.trim();
      final title = typedTitle.isNotEmpty ? typedTitle : proposal.title;

      // 2. Forma de Pagamento escolhida na revisão
      final matchedPaymentMethodId = selectedPm?.id;

      // 3. Regra de rateio entre membros
      // (categoria com dono vai 100% para o dono, como nos outros lançamentos)
      final splitRule = ExpenseLaunchDefaults.splitRule(
        category: state.categories
            .where((c) => c.id == matchedCategoryId)
            .firstOrNull,
        members: state.members,
        paidByMemberId: paidByMemberId,
      );

      // 4. Mapear sub-itens reconhecidos (InvoiceItemDraft -> HouseExpenseItem)
      final expenseId = 'exp_scan_${clock.now().millisecondsSinceEpoch}';
      final expenseItems = proposal.items.map((item) {
        final respMemberId = item.isPersonal
            ? (item.assignedMemberId ?? paidByMemberId)
            : null;
        return HouseExpenseItem(
          id: 'item_${clock.now().millisecondsSinceEpoch}_${item.id}',
          expenseId: expenseId,
          title: item.name,
          amount: item.totalPrice,
          categoryId: matchedCategoryId,
          responsibleMemberId: respMemberId,
          splitRule: item.isPersonal && respMemberId != null
              ? SplitRule.singleResponsible(respMemberId)
              : null,
        );
      }).toList();

      final finalCategoryId =
          matchedCategoryId ??
          (state.categories.isNotEmpty ? state.categories.first.id : '');
      final finalPaymentMethodId =
          matchedPaymentMethodId ?? state.paymentMethods.firstOrNull?.id;
      if (finalPaymentMethodId == null) {
        throw const ValidationFailure(
          'Cadastre uma forma de pagamento em Ajustes antes de lançar.',
        );
      }

      final scannedMethod = state.paymentMethods
          .where((p) => p.id == finalPaymentMethodId)
          .firstOrNull;
      // No cartão, a compra entra na fatura (o vencimento é calculado ao gravar)
      final waitsForInvoice =
          !isPayable && ExpenseLaunchDefaults.waitsForInvoice(scannedMethod);
      final documentDate = _documentDate;

      // Nota toda de um morador no cartão: empréstimo, como na importação da fatura
      final debtorId = PersonalCardPurchase.debtorOf(
        items: proposal.items,
        card: scannedMethod,
        alreadyPaid: !isPayable,
        hasOtherPayments: _extraPayments.any((p) => p.methodId != null || p.cents > 0),
        launcherId: paidByMemberId,
      );
      if (debtorId != null) {
        final debtorName = state.members.where((m) => m.id == debtorId).firstOrNull?.name;
        await sl<ImportRepository>().createInstallmentPurchase(
          InstallmentPurchase.build(
            title: title,
            description: proposal.items.map((i) => i.name).join('; '),
            total: proposal.totalAmount,
            count: 1,
            purchaseDate: documentDate,
            card: scannedMethod!,
            categoryId: finalCategoryId,
            paidByMemberId: paidByMemberId,
            splitRule: splitRule,
            debtorMemberId: debtorId,
            debtorName: debtorName,
            createdBy: currentUserId,
          ),
        );
        await financeCubit.loadCycleData(cycle: financeCubit.state.currentCycle);
        _clearDraftStore();
        widget.onProposalReady?.call(proposal);
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.creditGreen,
              content: Text(
                'Compra de ${debtorName ?? 'morador'} lançada como empréstimo no ${scannedMethod.name} '
                '(${proposal.totalAmount.format()}). 💳',
              ),
            ),
          );
        }
        return;
      }

      final isPremium =
          sl<AuthRepository>().isDemoMode ||
          (sl<AccountAccessCubit>().state.access?.isPremium ?? false);
      String? attachmentPath;
      if (isPremium && _scannedAttachmentFile != null) {
        try {
          final houseId = sl<AuthRepository>().currentHouse?.id ?? '';
          attachmentPath = await sl<ReceiptAttachmentService>().uploadReceipt(
            houseId: houseId,
            file: _scannedAttachmentFile!,
            expenseId: expenseId,
          );
        } catch (_) {}
      }

      final expense = HouseExpense(
        id: expenseId,
        title: title,
        amount: proposal.totalAmount,
        date: documentDate,
        dueDate: waitsForInvoice ? null : documentDate,
        categoryId: finalCategoryId,
        paidByMemberId: paidByMemberId,
        paymentMethodId: finalPaymentMethodId,
        splitRule: splitRule,
        paidOutOfPocket: waitsForInvoice ? false : paidOutOfPocket,
        status: waitsForInvoice || isPayable
            ? ExpenseStatus.pending
            : ExpenseStatus.paid,
        notes: proposal.merchantOrBeneficiary,
        items: expenseItems,
        attachmentPath: attachmentPath,
        attachmentName: attachmentPath != null
            ? _scannedAttachmentFile?.name
            : null,
        attachmentContentType: attachmentPath != null
            ? _scannedAttachmentFile?.contentType
            : null,
        attachmentSizeBytes: attachmentPath != null
            ? _scannedAttachmentFile?.sizeBytes
            : null,
      );

      // Nota paga com mais de um meio: uma despesa por meio, no mesmo grupo
      final extras = isPayable
          ? <PaymentPart>[]
          : [
              for (final p in _extraPayments)
                if (p.methodId != null || p.cents > 0)
                  PaymentPart(
                    paymentMethodId: p.methodId ?? '',
                    amountCents: p.cents,
                  ),
            ];
      final List<HouseExpense>? groupParts;
      if (extras.isEmpty) {
        groupParts = null;
      } else {
        final mainCents =
            expense.amount.cents - extras.fold<int>(0, (a, p) => a + p.amountCents);
        final parts = [
          PaymentPart(paymentMethodId: finalPaymentMethodId, amountCents: mainCents),
          ...extras,
        ];
        if (extras.any((p) => p.paymentMethodId.isEmpty)) {
          throw const ValidationFailure('Escolha o meio de cada parte do pagamento.');
        }
        final error = ExpensePaymentSplit.validate(expense.amount.cents, parts);
        if (error != null) throw ValidationFailure(error);
        final groupId = generateUuidV4();
        groupParts = ExpensePaymentSplit.build(
          note: expense,
          parts: parts,
          methods: {for (final m in state.paymentMethods) m.id: m},
          groupId: groupId,
          partId: (i) => i == 0 ? expense.id : '${expense.id}_p$i',
        );
      }

      // Persistir no repositório (espera o Supabase concluir)
      if (!await (groupParts != null
          ? financeCubit.addExpenseGroup(groupParts)
          : financeCubit.addExpense(expense))) {
        throw ValidationFailure(
          financeCubit.state.errorMessage ?? kSaveFailedMessage,
        );
      }

      _clearDraftStore();
      widget.onProposalReady?.call(proposal);

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.creditGreen,
            content: Text(
              isPayable
                  ? 'Conta "$title" lançada a pagar, vence em ${DateFormat('dd/MM').format(documentDate)}.'
                  : 'Proposta "$title" confirmada! Despesa de ${proposal.houseAmount.format()} lançada. 📋✅',
            ),
          ),
        );
      }
    } catch (err) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.debtRed,
            content: Text('Erro ao confirmar despesa: $err'),
          ),
        );
      }
    }
  }

  void _clearExtraPayments() {
    for (final p in _extraPayments) {
      p.dispose();
    }
    _extraPayments.clear();
  }

  /// Outros meios da nota, só para uma nota já paga (não conta a pagar).
  Widget _buildPaymentSplitEditor(List<PaymentMethod> methods, Money total) {
    final others = _extraPayments.fold<int>(0, (a, p) => a + p.cents);
    final main = total.cents - others;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const Key('scan_payment_split_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Pagar com mais de um meio'),
          subtitle: const Text('Ex.: parte no vale, parte no cartão'),
          value: _extraPayments.isNotEmpty,
          onChanged: (on) => setState(() {
            if (on) {
              _extraPayments.add(_ScanPaymentPart());
            } else {
              _clearExtraPayments();
            }
          }),
        ),
        for (final (index, part) in _extraPayments.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    key: Key('scan_payment_split_method_$index'),
                    initialValue: part.methodId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Também pago com',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    items: [
                      for (final m in methods)
                        if (m.id != _selectedPaymentMethodId)
                          DropdownMenuItem(
                            value: m.id,
                            child: Text(m.name, overflow: TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) => setState(() => part.methodId = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: MoneyTextFormField(
                    key: Key('scan_payment_split_amount_$index'),
                    controller: part.controller,
                    allowEmpty: true,
                    decoration: InputDecoration(
                      labelText: 'Valor',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onChanged: (m) => setState(() => part.cents = m.cents),
                  ),
                ),
                IconButton(
                  tooltip: 'Remover meio',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                    _extraPayments.removeAt(index).dispose();
                  }),
                ),
              ],
            ),
          ),
        if (_extraPayments.isNotEmpty) ...[
          TextButton.icon(
            onPressed: () => setState(() => _extraPayments.add(_ScanPaymentPart())),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Adicionar meio'),
          ),
          Text(
            main > 0
                ? 'No meio principal: ${Money(main).format()}'
                : 'Os outros meios passam do valor da nota.',
            style: TextStyle(
              color: main > 0 ? null : AppColors.debtRed,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (sl.isRegistered<CaptureBackgroundQueue>()) {
      sl<CaptureBackgroundQueue>().isEditingInForeground =
          _currentProposal != null;
    }
    // Depois do quadro: o visor já entrou (ou saiu) da tela
    if (_scannerController != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncCamera());
    }

    if (_isProcessing) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 24),
            Text(
              _processingMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'A inteligência artificial está auditando itens, valores e vencimento.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    if (_currentProposal != null) {
      // Rola e sobe com o teclado: a revisão tem campo de texto
      return SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _buildReviewProposalView(theme),
      );
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.qr_code_scanner_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Captura Inteligente',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  HelpTip(HelpTopics.scanner),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Seletor de Modo
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.camera_alt_outlined),
                label: Text('Escanear / Foto / PDF'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.keyboard_alt_outlined),
                label: Text('Linha Digitável'),
              ),
            ],
            selected: {_activeTabIndex},
            onSelectionChanged: (set) {
              setState(() {
                _activeTabIndex = set.first;
              });
            },
          ),
          if (_savedDraft != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('capture_draft_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  Text(
                    'Revisão em andamento: ${_savedDraft!.displayTitle} '
                    '(salva em ${DateFormat('dd/MM HH:mm').format(_savedDraft!.savedAt)})',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  FilledButton(
                    key: const Key('capture_resume_draft'),
                    onPressed: _resumeSavedDraft,
                    child: const Text('Retomar'),
                  ),
                  TextButton(
                    key: const Key('capture_discard_draft'),
                    onPressed: _discardSavedDraft,
                    child: const Text('Descartar'),
                  ),
                ],
              ),
            ),
          ],
          if (sl.isRegistered<CaptureBackgroundQueue>() &&
              sl<CaptureBackgroundQueue>().isActive) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('capture_background_active_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      sl<CaptureBackgroundQueue>().state.value.message ??
                          'Processando captura em segundo plano...',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),

          if (_activeTabIndex == 0) ...[
            // Visor da Câmera (Real ou Fallback com mira)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: 220,
                decoration: BoxDecoration(
                  color: theme.brightness == Brightness.dark
                      ? Colors.white10
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (_isCameraActive && _scannerController != null)
                      MobileScanner(
                        controller: _scannerController!,
                        onDetect: _onBarcodeDetected,
                        errorBuilder: (context, error) {
                          return _buildCameraFallback(theme);
                        },
                      )
                    else
                      _buildCameraFallback(theme),

                    // Mira do Scanner sobreposta
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.6),
                              width: 2,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),

                    if (_isCameraActive && _scannerController != null)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: Colors.black45,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.cameraswitch_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            tooltip: 'Alternar Câmera / Webcam',
                            onPressed: _switchCamera,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'O visor lê o código de barras do boleto e o QR da nota fiscal. '
              'Se a Sefaz do estado não entregar a nota, o app pede uma foto do cupom para a IA ler.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),

            // Botões de Ação para Foto / Galeria / PDF
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.photo_camera_rounded, size: 18),
                    label: const Text(
                      'Tirar Foto',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () => _pickImage(ImageSource.camera),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text(
                      'Galeria',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () => _pickImage(ImageSource.gallery),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 18,
                      color: Colors.redAccent,
                    ),
                    label: const Text(
                      'PDF / Doc',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _pickPdfOrDocument,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Botão Simulador (disponível apenas no Modo Demonstração)
            if (sl<AuthRepository>().isDemoMode) ...[
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.flash_on_rounded, size: 20),
                label: const Text(
                  'Simular Leitura de Cupom NFC-e (Mercado)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                onPressed: _simulateNfceScan,
              ),
            ],
          ] else ...[
            // Entrada manual de Linha Digitável de Boleto
            TextField(
              controller: _barcodeController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Linha digitável ou código de barras',
                hintText:
                    'Ex: 34191.79001 01043.510047 91020.150008 4 98760000021540',
                prefixIcon: const Icon(Icons.barcode_reader),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.check_rounded),
              label: const Text(
                'Validar e Extrair Boleto',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              onPressed: _processManualBoleto,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCameraFallback(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.qr_code_2_rounded,
              size: 36,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Aponte para o código de barras do boleto ou o QR da nota',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            kIsWeb
                ? 'Se a câmera estiver bloqueada no navegador, clique no cadeado da URL ou redefina permissões.'
                : 'Enquadramento automático com inteligência local',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
          ),
          if (kIsWeb) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
              ),
              icon: const Icon(Icons.videocam_rounded, size: 16),
              label: const Text(
                'Tentar Ativar Webcam',
                style: TextStyle(fontSize: 11),
              ),
              onPressed: _initCamera,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReviewProposalView(ThemeData theme) {
    final proposal = _currentProposal!;
    final isNfce = proposal.documentType == DocumentType.nfce;
    final isBoleto = proposal.documentType == DocumentType.boleto;
    if (_reviewedProposalId != proposal.id) {
      _suppressDraftSave = true;
      _reviewedProposalId = proposal.id;
      _initialProposalTitle = proposal.title;
      _titleController.text = proposal.title;
      _originalItems = proposal.items;
      _originalAmountCents = proposal.items.fold<int>(
            0,
            (sum, i) => sum + i.totalPrice.cents,
          ) >
              0
          ? proposal.items.fold<int>(0, (sum, i) => sum + i.totalPrice.cents)
          : proposal.totalAmount.cents;
      _amountController.text = proposal.totalAmount.cents > 0
          ? (proposal.totalAmount.cents / 100).toStringAsFixed(2)
          : '';
      _selectedCategoryId = null;
      _dueDate = isBoleto ? proposal.dueDate : null;
      _alreadyPaid = !isBoleto;
      _markRecurring = false;
      _recurringVariable = true;
      _documentDate = proposal.date;
      _paidOn = clock.now();
      _knownBills = const [];
      _useKnownBill = null;
      _knownBillDismissed = false;
      _knownInvoices = const [];
      _useInvoice = null;
      _invoiceDismissed = false;
      _suppressDraftSave = false;
      _savedDraft = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _saveDraftNow();
        if (isBoleto && _dueDate != null) _lookForKnownBill(proposal);
      });
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isNfce
                          ? Icons.receipt_long_rounded
                          : Icons.request_quote_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Revisar Lançamento',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (sl.isRegistered<CaptureBackgroundQueue>() &&
              sl<CaptureBackgroundQueue>().state.value.status ==
                  BackgroundCaptureStatus.ready &&
              sl<CaptureBackgroundQueue>().state.value.draft != null) ...[
            Container(
              key: const Key('capture_late_ai_banner'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.creditGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.creditGreen.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 18,
                        color: AppColors.creditGreen,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'A leitura por IA ficou pronta. Aplicar nos campos vazios sem apagar o que você já digitou?',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        key: const Key('capture_apply_late_ai'),
                        onPressed: () {
                          final bg = sl<CaptureBackgroundQueue>();
                          final lateDraft = bg.state.value.draft;
                          bg.acknowledge();
                          if (lateDraft != null) {
                            _applyLateAiDraft(lateDraft.proposal);
                          }
                        },
                        child: const Text('Aplicar nos campos vazios'),
                      ),
                      TextButton(
                        key: const Key('capture_dismiss_late_ai'),
                        onPressed: () {
                          sl<CaptureBackgroundQueue>().acknowledge();
                          setState(() {});
                        },
                        child: const Text('Ignorar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          TextField(
            controller: _titleController,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Título do gasto',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              prefixIcon: const Icon(Icons.edit_note_rounded),
            ),
          ),
          const SizedBox(height: 12),

          // Card de Resumo Financeiro
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.brightness == Brightness.dark
                  ? Colors.white10
                  : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Valor',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      if (proposal.merchantOrBeneficiary != null)
                        Text(
                          proposal.merchantOrBeneficiary!,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                    decoration: const InputDecoration(
                      prefixText: 'R\$ ',
                      hintText: '0,00',
                      isDense: true,
                      border: InputBorder.none,
                      suffixIcon: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      suffixIconConstraints: BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                    ),
                    onChanged: _onAmountChanged,
                  ),
                ),
              ],
            ),
          ),
          if (_originalAmountCents > 0 &&
              proposal.totalAmount.cents > 0 &&
              proposal.totalAmount.cents != _originalAmountCents)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                proposal.totalAmount.cents < _originalAmountCents
                    ? 'Desconto de ${Money(_originalAmountCents - proposal.totalAmount.cents).format()} sobre ${Money(_originalAmountCents).format()}'
                    : 'Acréscimo de ${Money(proposal.totalAmount.cents - _originalAmountCents).format()} sobre ${Money(_originalAmountCents).format()}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: proposal.totalAmount.cents < _originalAmountCents
                      ? AppColors.creditGreen
                      : Colors.orange,
                ),
              ),
            ),
          if (proposal.totalAmount.cents == 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.amber.shade700.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: Colors.amber,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Dica: Cadastre sua chave gratuita do Gemini em Ajustes > Assistente IA para leitura com IA, ou digite o valor manualmente no campo acima.',
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_scannedAttachmentFile != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.creditGreen.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.creditGreen.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _scannedAttachmentFile!.name.toLowerCase().endsWith('.pdf')
                        ? Icons.picture_as_pdf_rounded
                        : Icons.receipt_long_rounded,
                    color: AppColors.creditGreen,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _scannedAttachmentFile!.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Comprovante vinculado • ${_formatAttachmentSize(_scannedAttachmentFile!.sizeBytes)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.creditGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.visibility_outlined,
                      size: 20,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Visualizar comprovante',
                    onPressed: () {
                      ReceiptViewerModal.show(
                        context,
                        localBytes: _scannedAttachmentFile!.bytes,
                        attachmentName: _scannedAttachmentFile!.name,
                        attachmentContentType:
                            _scannedAttachmentFile!.contentType,
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Colors.grey,
                    ),
                    tooltip: 'Desvincular',
                    onPressed: () {
                      setState(() {
                        _scannedAttachmentFile = null;
                      });
                      _scheduleDraftSave();
                    },
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Lista os itens reconhecidos com toggle de "Item Pessoal"
          if (proposal.items.isNotEmpty) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Itens Reconhecidos (${proposal.items.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text(
                    'Adicionar Sub-Item',
                    style: TextStyle(fontSize: 12),
                  ),
                  onPressed: _addNewItem,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: proposal.items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, idx) {
                  final item = proposal.items[idx];
                  final members = context.read<FinanceCubit>().state.members;
                  final assignedMember =
                      item.isPersonal && item.assignedMemberId != null
                      ? members
                            .where((m) => m.id == item.assignedMemberId)
                            .firstOrNull
                      : null;
                  final assignedSuffix = assignedMember != null
                      ? ' (${assignedMember.name.split(' ').first})'
                      : '';

                  return ListTile(
                    dense: true,
                    onTap: () => _editItemDetails(idx),
                    title: Text(
                      item.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      item.isPersonal
                          ? '${item.quantity}x • ${item.unitPrice.format()} • Pessoal${assignedMember != null ? " de ${assignedMember.name}" : ""}'
                          : '${item.quantity}x • ${item.unitPrice.format()} • Toque para editar',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.totalPrice.format(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            item.isPersonal ? 'Pessoal$assignedSuffix' : 'Casa',
                            style: const TextStyle(fontSize: 10),
                          ),
                          selected: item.isPersonal,
                          selectedColor: AppColors.debtRed.withValues(
                            alpha: 0.15,
                          ),
                          onSelected: (val) {
                            if (val &&
                                members.length > 1 &&
                                item.assignedMemberId == null) {
                              _editItemDetails(idx);
                            } else {
                              final currentUserId =
                                  sl<AuthRepository>().currentUser?.id;
                              setState(() {
                                final updatedItems =
                                    List<InvoiceItemDraft>.from(proposal.items);
                                updatedItems[idx] = item.copyWith(
                                  isPersonal: val,
                                  assignedMemberId: val
                                      ? (item.assignedMemberId ??
                                            currentUserId ??
                                            members.firstOrNull?.id)
                                      : null,
                                );
                                if (idx < _originalItems.length) {
                                  final updatedOrig =
                                      List<InvoiceItemDraft>.from(
                                        _originalItems,
                                      );
                                  updatedOrig[idx] = updatedOrig[idx].copyWith(
                                    isPersonal: val,
                                    assignedMemberId:
                                        updatedItems[idx].assignedMemberId,
                                  );
                                  _originalItems = updatedOrig;
                                }
                                _currentProposal = proposal.copyWith(
                                  items: updatedItems,
                                );
                              });
                              _scheduleDraftSave();
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.edit_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          tooltip: 'Editar item',
                          onPressed: () => _editItemDetails(idx),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Casa: ${proposal.houseAmount.format()}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    'Pessoal: ${proposal.personalItemsAmount.format()}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: AppColors.debtRed,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          if (isBoleto)
            ..._boletoFields(theme, proposal)
          else
            ..._documentFields(theme),

          // Categoria (conta já prevista mantém a dela; fatura não vira despesa)
          if (_useKnownBill == null && _useInvoice == null)
            Builder(
              builder: (context) {
                final categories = context
                    .watch<FinanceCubit>()
                    .state
                    .categories;
                if (categories.isEmpty) return const SizedBox.shrink();
                final currentId =
                    categories.any((c) => c.id == _selectedCategoryId)
                    ? _selectedCategoryId
                    : _suggestedCategoryId(proposal, categories);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('scan_category_${proposal.id}'),
                    initialValue: currentId,
                    decoration: InputDecoration(
                      labelText: 'Categoria',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.category_outlined),
                    ),
                    items: categories.map((c) {
                      return DropdownMenuItem(value: c.id, child: Text(c.name));
                    }).toList(),
                    onChanged: (val) {
                      setState(() => _selectedCategoryId = val);
                      _scheduleDraftSave();
                    },
                  ),
                );
              },
            ),

          // Forma de Pagamento (conta a pagar: o meio é escolhido ao pagar)
          if (_alreadyPaid)
            Builder(
              builder: (context) {
                final paymentMethods = context
                    .watch<FinanceCubit>()
                    .state
                    .paymentMethods;
                if (paymentMethods.isEmpty) return const SizedBox.shrink();
                final currentPm =
                    paymentMethods
                        .where((p) => p.id == _selectedPaymentMethodId)
                        .firstOrNull ??
                    paymentMethods.first;
                final isHouse =
                    currentPm.ownerMemberId == null ||
                    currentPm.id == 'pm_caixa';
                final financeState = context.read<FinanceCubit>().state;
                final debtorId = PersonalCardPurchase.debtorOf(
                  items: proposal.items,
                  card: currentPm,
                  alreadyPaid: _alreadyPaid,
                  hasOtherPayments: _extraPayments.isNotEmpty,
                  launcherId: currentPm.ownerMemberId ??
                      sl<AuthRepository>().currentUser?.id,
                );
                final debtorName = debtorId == null
                    ? null
                    : financeState.members
                              .where((m) => m.id == debtorId)
                              .firstOrNull
                              ?.name ??
                          'o morador';

                return DropdownButtonFormField<String>(
                  initialValue: currentPm.id,
                  decoration: InputDecoration(
                    labelText: 'Forma de Pagamento',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    prefixIcon: const Icon(Icons.credit_card_rounded),
                    helperText: debtorName != null
                        ? 'Tudo pessoal: vira empréstimo de $debtorName, como na fatura'
                        : isHouse
                        ? 'Meio da Casa: despesa conjunta (sem reembolso pessoal)'
                        : 'Meio pessoal: a Casa reembolsa quem pagou',
                  ),
                  items: paymentMethods.map((pm) {
                    return DropdownMenuItem(value: pm.id, child: Text(pm.name));
                  }).toList(),
                  onChanged: (val) {
                    setState(() => _selectedPaymentMethodId = val);
                    _scheduleDraftSave();
                  },
                );
              },
            ),
          if (_alreadyPaid)
            Builder(
              builder: (context) => _buildPaymentSplitEditor(
                context.watch<FinanceCubit>().state.paymentMethods,
                proposal.totalAmount,
              ),
            ),
          const SizedBox(height: 20),

          // Botões de Confirmação
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          _clearDraftStore();
                          setState(() {
                            _clearExtraPayments();
                            _currentProposal = null;
                          });
                        },
                  child: const Text('Voltar / Re-escanear'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed:
                      _isSubmitting ||
                          (isBoleto &&
                              (_dueDate == null ||
                                  proposal.totalAmount.cents <= 0))
                      ? null
                      : _confirmProposal,
                  child: _isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Confirmar Lançamento',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickDocumentDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _documentDate,
      firstDate: DateTime(
        [
          _documentDate.year - 5,
          clock.now().year - 10,
          2015,
        ].reduce((a, b) => a < b ? a : b),
        1,
        1,
      ),
      lastDate: DateTime(
        [
          _documentDate.year + 5,
          clock.now().year + 10,
          2035,
        ].reduce((a, b) => a > b ? a : b),
        12,
        31,
      ),
      helpText: _alreadyPaid ? 'Dia da compra' : 'Vencimento',
    );
    if (picked != null && mounted) {
      setState(
        () =>
            _documentDate = DateTime(picked.year, picked.month, picked.day, 12),
      );
      _scheduleDraftSave();
    }
  }

  /// Nota e cupom: já pagos (na data da compra) ou a pagar (com vencimento).
  List<Widget> _documentFields(ThemeData theme) {
    final dayFormat = DateFormat('dd/MM/yyyy');
    return [
      SegmentedButton<bool>(
        key: const Key('scan_paid_choice'),
        segments: const [
          ButtonSegment(
            value: true,
            label: Text('Já paguei'),
            icon: Icon(Icons.check_circle_outline, size: 16),
          ),
          ButtonSegment(
            value: false,
            label: Text('A pagar'),
            icon: Icon(Icons.schedule_rounded, size: 16),
          ),
        ],
        selected: {_alreadyPaid},
        onSelectionChanged: _isSubmitting
            ? null
            : (value) {
                setState(() {
                  _alreadyPaid = value.first;
                  // Já paga não pode ficar no futuro
                  final now = clock.now();
                  if (_alreadyPaid && _documentDate.isAfter(now)) {
                    _documentDate = DateTime(now.year, now.month, now.day, 12);
                  }
                });
                _scheduleDraftSave();
              },
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: const Key('scan_document_date'),
        icon: Icon(
          _alreadyPaid ? Icons.event_available_rounded : Icons.event_rounded,
          size: 18,
        ),
        label: Text(
          _alreadyPaid
              ? 'Compra em ${dayFormat.format(_documentDate)}'
              : 'Vence em ${dayFormat.format(_documentDate)}',
        ),
        onPressed: _isSubmitting ? null : _pickDocumentDate,
      ),
      if (!_alreadyPaid)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Fica em "A Vencer" até ser paga. Ao pagar, você escolhe o meio de pagamento.',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
          ),
        ),
      const SizedBox(height: 12),
    ];
  }

  /// Código para copiar, vencimento, situação e conta já prevista.
  List<Widget> _boletoFields(ThemeData theme, CaptureProposal proposal) {
    final dayFormat = DateFormat('dd/MM/yyyy');
    final knownBill = _knownBills.firstOrNull;
    final knownInvoice = _knownInvoices.firstOrNull;
    return [
      if (proposal.rawCode != null) ...[
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  proposal.rawCode!,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 18),
                tooltip: 'Copiar código',
                onPressed: () => copyWithFeedback(
                  context,
                  proposal.rawCode!,
                  onCopied: const SnackBar(
                    content: Text('Código do boleto copiado.'),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton.icon(
        key: const Key('scan_due_date'),
        icon: const Icon(Icons.event_rounded, size: 18),
        label: Text(
          _dueDate == null
              ? 'Informar vencimento'
              : 'Vence em ${dayFormat.format(_dueDate!)}',
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: _dueDate == null ? AppColors.debtRed : null,
        ),
        onPressed: _isSubmitting ? null : () => _pickDueDate(proposal),
      ),
      if (_dueDate == null)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Este código não traz o vencimento: informe a data impressa no boleto.',
            style: TextStyle(fontSize: 12, color: AppColors.debtRed),
          ),
        ),
      const SizedBox(height: 12),
      if (knownInvoice != null && !_invoiceDismissed)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color:
                (_useInvoice != null
                        ? AppColors.creditGreen
                        : AppColors.folegoWarning)
                    .withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _useInvoice != null
                    ? 'Vai guardar o código na fatura ${knownInvoice.card.name}, sem lançar despesa: '
                          'as compras já estão nela. Para pagar, use "Pagar" na fatura.'
                    : 'Parece o boleto da fatura ${knownInvoice.card.name} '
                          '(vence ${DateFormat('dd/MM').format(knownInvoice.dueDate)}, ${knownInvoice.total.format()} no app).',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  if (_useInvoice == null)
                    TextButton(
                      key: const Key('scan_use_invoice'),
                      onPressed: () => setState(() {
                        _useInvoice = knownInvoice;
                        _useKnownBill = null;
                        _alreadyPaid = false;
                      }),
                      child: const Text('É esta fatura'),
                    ),
                  TextButton(
                    onPressed: () => setState(() {
                      _useInvoice = null;
                      _invoiceDismissed = true;
                    }),
                    child: const Text('Não é fatura'),
                  ),
                ],
              ),
            ],
          ),
        ),
      if (_useInvoice == null && knownBill != null && !_knownBillDismissed)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color:
                (_useKnownBill != null
                        ? AppColors.creditGreen
                        : AppColors.folegoWarning)
                    .withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _useKnownBill != null
                    ? 'Vai atualizar a conta "${knownBill.title}" já prevista (valor, vencimento e código), sem lançar outra.'
                    : 'Parece a conta "${knownBill.title}" já prevista '
                          '(vence ${DateFormat('dd/MM').format(knownBill.effectiveDueDate)}, ${knownBill.amount.format()}).',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  if (_useKnownBill == null)
                    TextButton(
                      key: const Key('scan_use_known_bill'),
                      onPressed: () =>
                          setState(() => _useKnownBill = knownBill),
                      child: const Text('É esta conta'),
                    ),
                  TextButton(
                    onPressed: () => setState(() {
                      _useKnownBill = null;
                      _knownBillDismissed = true;
                    }),
                    child: const Text('É outra conta'),
                  ),
                ],
              ),
            ],
          ),
        ),
      if (_useInvoice == null) ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('A pagar'),
              icon: Icon(Icons.schedule_rounded, size: 16),
            ),
            ButtonSegment(
              value: true,
              label: Text('Já paga'),
              icon: Icon(Icons.check_circle_outline, size: 16),
            ),
          ],
          selected: {_alreadyPaid},
          onSelectionChanged: _isSubmitting
              ? null
              : (value) {
                  setState(() => _alreadyPaid = value.first);
                  _scheduleDraftSave();
                },
        ),
        const SizedBox(height: 8),
        if (_alreadyPaid)
          OutlinedButton.icon(
            icon: const Icon(Icons.event_available_rounded, size: 18),
            label: Text('Paga em ${dayFormat.format(_paidOn)}'),
            onPressed: _isSubmitting ? null : _pickPaidOn,
          )
        else
          Text(
            'Fica em "A Vencer" até ser paga. Ao pagar, você escolhe o meio de pagamento: '
            'o da casa sai do caixa; o de um morador, ele é reembolsado no fechamento.',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
          ),
        const SizedBox(height: 12),
        if (_canMarkRecurring) ...[
          _recurringToggle(theme),
          const SizedBox(height: 12),
        ],
      ],
    ];
  }

  /// Dá para marcar como recorrente: não é boleto de fatura e a conta prevista
  /// escolhida (se houver) ainda não faz parte de uma série.
  bool get _canMarkRecurring {
    if (_useInvoice != null) return false;
    final known = _useKnownBill;
    return known == null ||
        (!known.isRecurring && known.recurringSeriesId == null);
  }

  /// "Repetir todo mês": a conta (luz, água, condomínio...) passa a ser
  /// prevista nos próximos meses, no dia do vencimento deste boleto.
  Widget _recurringToggle(ThemeData theme) {
    final dueDay = _dueDate?.day;
    return Material(
      color: _markRecurring
          ? AppColors.primary.withValues(alpha: 0.06)
          : theme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: _markRecurring
              ? AppColors.primary.withValues(alpha: 0.4)
              : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const Key('scan_mark_recurring'),
            secondary: Icon(
              Icons.repeat_rounded,
              color: _markRecurring ? AppColors.primary : Colors.grey,
            ),
            title: const Text(
              'Repetir todo mês (conta recorrente)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            subtitle: Text(
              _markRecurring
                  ? 'Fica prevista todo mês${dueDay != null ? ', vencendo no dia $dueDay' : ''}.'
                  : 'Para contas como luz, água, gás, internet ou condomínio.',
              style: const TextStyle(fontSize: 12),
            ),
            value: _markRecurring,
            onChanged: _isSubmitting
                ? null
                : (value) {
                    setState(() => _markRecurring = value);
                    _scheduleDraftSave();
                  },
          ),
          if (_markRecurring)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      avatar: const Icon(Icons.trending_up_rounded, size: 16),
                      label: const Center(child: Text('Valor variável')),
                      selected: _recurringVariable,
                      selectedColor: AppColors.primary.withValues(alpha: 0.15),
                      onSelected: _isSubmitting
                          ? null
                          : (selected) {
                              if (!selected) return;
                              setState(() => _recurringVariable = true);
                              _scheduleDraftSave();
                            },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      avatar: const Icon(Icons.lock_clock_rounded, size: 16),
                      label: const Center(child: Text('Valor fixo')),
                      selected: !_recurringVariable,
                      selectedColor: AppColors.primary.withValues(alpha: 0.15),
                      onSelected: _isSubmitting
                          ? null
                          : (selected) {
                              if (!selected) return;
                              setState(() => _recurringVariable = false);
                              _scheduleDraftSave();
                            },
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// O que fazer quando a Sefaz não entrega a nota do QR lido ao vivo.
enum _QrFallback { photo, typeValue }

enum _AiRetryChoice { retry, background, manual }

/// A IA está no limite ou sobrecarregada. Com espera possível, conta os
/// segundos e tenta de novo sozinha; com a cota do dia esgotada, não promete
/// espera. A foto continua guardada nos dois casos.
class _AiRetryDialog extends StatefulWidget {
  final CaptureAiError error;
  final bool autoRetry;
  const _AiRetryDialog({required this.error, required this.autoRetry});

  @override
  State<_AiRetryDialog> createState() => _AiRetryDialogState();
}

class _AiRetryDialogState extends State<_AiRetryDialog> {
  Timer? _timer;
  late int _secondsLeft = widget.error.retryAfterSeconds ?? 0;

  @override
  void initState() {
    super.initState();
    if (widget.autoRetry && _secondsLeft > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_secondsLeft <= 1) {
          timer.cancel();
          Navigator.pop(context, _AiRetryChoice.retry);
        } else {
          setState(() => _secondsLeft--);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOff = widget.error.scope == CaptureAiScope.off;
    final isOffline = widget.error.scope == CaptureAiScope.offline;
    // IA desligada no painel se comporta como o limite do dia: esperar não adianta
    final isDaily = widget.error.scope == CaptureAiScope.day || isOff;
    final counting = widget.autoRetry && _secondsLeft > 0;
    return AlertDialog(
      title: Text(
        isOffline
            ? 'Sem internet'
            : isOff
            ? 'Leitura por IA pausada'
            : isDaily
            ? 'Limite de leituras de hoje'
            : 'A leitura por IA está ocupada',
      ),
      content: Text(
        isOffline
            ? 'A leitura por IA precisa de internet. Sua foto fica guardada e é lida sozinha quando a conexão voltar; '
                  'se preferir, preencha à mão agora e a leitura completa os campos vazios depois.'
            : isDaily
            ? '${widget.error.message}\n\nSua foto está guardada: você pode preencher à mão.'
            : counting
            ? 'Tentando de novo em $_secondsLeft s. Sua foto está guardada.'
            : '${widget.error.message}\n\nSua foto está guardada.',
      ),
      actions: [
        if (isDaily)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        TextButton(
          key: const Key('ai_retry_manual'),
          onPressed: () => Navigator.pop(context, _AiRetryChoice.manual),
          child: const Text('Preencher à mão'),
        ),
        if (!isDaily)
          TextButton(
            key: const Key('ai_retry_background'),
            onPressed: () => Navigator.pop(context, _AiRetryChoice.background),
            child: Text(isOffline ? 'Ler quando voltar' : 'Continuar em 2º plano'),
          ),
        if (!isDaily)
          FilledButton(
            key: const Key('ai_retry_now'),
            onPressed: () => Navigator.pop(context, _AiRetryChoice.retry),
            child: Text(counting ? 'Tentar agora' : 'Tentar de novo'),
          ),
      ],
    );
  }
}


/// Um meio de pagamento a mais da nota lida (valor digitado à mão).
class _ScanPaymentPart {
  String? methodId;
  int cents = 0;
  final controller = MoneyTextEditingController();
  void dispose() => controller.dispose();
}
