import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../common/formatter/id_formatter.dart';
import '../../consts.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/server_model.dart';
import '../../utils/android_documents.dart';
import 'home_page.dart';
import 'simple_devices_page.dart';

const _kIntroDoneKey = 'simple-intro-done';
const _kFolderSetupKey = 'android-file-transfer-folder-setup';

/// Main screen of RustDesk Simple.
///
/// Keeps the original RustDesk connection, relay and encryption code paths and
/// only replaces the presentation with a short, guided flow in Portuguese.
class SimpleHomePage extends StatefulWidget implements PageShape {
  @override
  final String title = 'Início';

  @override
  final Widget icon = const Icon(Icons.home_rounded);

  @override
  final List<Widget> appBarActions = [];

  final VoidCallback onOpenChat;

  SimpleHomePage({Key? key, required this.onOpenChat}) : super(key: key);

  @override
  State<SimpleHomePage> createState() => _SimpleHomePageState();
}

class _SimpleHomePageState extends State<SimpleHomePage>
    with WidgetsBindingObserver {
  final _idController = TextEditingController();

  bool _showIntro = true;
  bool _androidReady = false;
  bool _notifGranted = true;
  bool _overlayGranted = true;
  bool _audioGranted = true;
  bool _folderConfigured = false;
  bool _starting = false;
  final Set<String> _requested = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _showIntro =
        bind.getLocalFlutterOption(k: _kIntroDoneKey) != 'Y';
    _folderConfigured =
        bind.getLocalFlutterOption(k: _kFolderSetupKey) == 'Y';
    _idController.addListener(_onIdChanged);
    gFFI.serverModel.checkAndroidPermission();
    gFFI.invokeMethod("check_service");
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      gFFI.invokeMethod("check_service");
      gFFI.serverModel.fetchID();
    });
    Future.microtask(() async {
      final lastId = await bind.mainGetLastRemoteId();
      if (mounted && _idController.text.isEmpty && lastId.isNotEmpty) {
        _idController.text = formatID(lastId);
      }
      await _refreshAndroidPermissions();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _idController.removeListener(_onIdChanged);
    _idController.dispose();
    super.dispose();
  }

  void _onIdChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _refreshAndroidPermissions();
    gFFI.serverModel.checkAndroidPermission();
    gFFI.invokeMethod("check_service");
    gFFI.serverModel.fetchID();
    if (mounted) {
      final configured =
          bind.getLocalFlutterOption(k: _kFolderSetupKey) == 'Y';
      if (configured != _folderConfigured) {
        setState(() => _folderConfigured = configured);
      }
    }
  }

  Future<void> _refreshAndroidPermissions() async {
    if (!isAndroid) return;
    var notif = true;
    var overlay = true;
    var audio = true;
    try {
      if (androidVersion >= 33) {
        notif = await AndroidPermissionManager.check(kAndroid13Notification);
      }
      if (androidVersion >= 23) {
        overlay = await AndroidPermissionManager.check(kSystemAlertWindow);
      }
      if (androidVersion >= 30) {
        audio = await AndroidPermissionManager.check(kRecordAudio);
      }
    } catch (_) {}
    if (!mounted) return;
    if (!_androidReady ||
        notif != _notifGranted ||
        overlay != _overlayGranted ||
        audio != _audioGranted) {
      setState(() {
        _androidReady = true;
        _notifGranted = notif;
        _overlayGranted = overlay;
        _audioGranted = audio;
      });
    }
  }

  Future<void> _connectWithId(String id, {bool files = false}) async {
    final clean = id.replaceAll(' ', '').trim();
    if (clean.isEmpty) {
      showToast('Introduza o ID do dispositivo remoto.');
      return;
    }
    FocusScope.of(context).unfocus();
    await connect(context, clean, isFileTransfer: files);
  }

  Future<void> _connectFromField({bool files = false}) async {
    await _connectWithId(_idController.text, files: files);
  }

  void _copyId(String value) {
    Clipboard.setData(ClipboardData(text: value.trim()));
    showToast('ID copiado.');
  }

  Future<void> _startAssistance() async {
    if (gFFI.serverModel.isStart) {
      await _confirmStop();
      return;
    }
    if (_starting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Receber assistência'),
        content: const SingleChildScrollView(
          child: Text(
            'A partilha do ecrã vai começar. O Android vai pedir autorização '
            'para capturar o ecrã.\n\n'
            'Cada pedido de ligação terá de ser autorizado por si com o botão '
            '«Autorizar sessão».\n\n'
            'Enquanto a partilha estiver ativa, aparece uma indicação no ecrã '
            'e pode interrompê-la a qualquer momento.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Iniciar partilha'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _starting = true);
    try {
      await gFFI.serverModel.beginAssistance();
    } catch (e) {
      showToast('Não foi possível iniciar a partilha: $e');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
    if (mounted) await _refreshAndroidPermissions();
  }

  Future<void> _confirmStop() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Interromper partilha'),
        content: const Text(
            'A partilha de ecrã e todas as sessões ligadas a este dispositivo '
            'serão terminadas.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Parar partilha'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await gFFI.serverModel.stopService();
      if (mounted) setState(() {});
    }
  }

  Future<void> _openAccessibilitySettings() async {
    AndroidPermissionManager.startAction(kActionAccessibilitySettings);
  }

  Future<void> _requestNotification() async {
    if (await AndroidPermissionManager.check(kAndroid13Notification)) {
      await _refreshAndroidPermissions();
      return;
    }
    _requested.add(kAndroid13Notification);
    if (mounted) setState(() {});
    final ok = await AndroidPermissionManager.request(kAndroid13Notification);
    if (!mounted) return;
    await _refreshAndroidPermissions();
    if (!ok && mounted) {
      showToast(
          'Permissão de notificações não concedida. Pode ativá-la nas definições.');
    }
  }

  Future<void> _requestAudio() async {
    if (await AndroidPermissionManager.check(kRecordAudio)) {
      await _refreshAndroidPermissions();
      return;
    }
    _requested.add(kRecordAudio);
    if (mounted) setState(() {});
    final ok = await AndroidPermissionManager.request(kRecordAudio);
    if (!mounted) return;
    await _refreshAndroidPermissions();
    if (!ok && mounted) {
      showToast(
          'Permissão de microfone não concedida. Pode ativá-la nas definições.');
    }
  }

  Future<void> _openOverlaySettings() async {
    if (await AndroidPermissionManager.check(kSystemAlertWindow)) {
      await _refreshAndroidPermissions();
      return;
    }
    AndroidPermissionManager.startAction(kActionManageOverlayPermission);
  }

  Future<void> _chooseFolder() async {
    try {
      final selected = await AndroidDocuments.selectFolder(share: true);
      if (selected != null) {
        await bind.setLocalFlutterOption(k: _kFolderSetupKey, v: 'Y');
        if (mounted) {
          setState(() => _folderConfigured = true);
          showToast(
              'Pasta configurada: ${AndroidDocuments.displayPath(selected['path'] as String)}');
        }
      }
    } catch (e) {
      showToast(e.toString());
    }
  }

  void _dismissIntro() {
    bind.setLocalFlutterOption(k: _kIntroDoneKey, v: 'Y');
    setState(() => _showIntro = false);
  }

  void _showAppsInfo() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apps'),
        content: const SingleChildScrollView(
          child: Text(
            'O módulo Apps funciona durante uma sessão de controlo remoto num '
            'dispositivo Android.\n\n'
            '1. Ligue-se a um dispositivo Android com «Controlar dispositivo».\n'
            '2. Toque no botão «Apps» na barra de ferramentas (ou em ⋮ → Apps) '
            'para abrir as aplicações recentes no dispositivo controlado.\n\n'
            'O acesso de acessibilidade tem de estar ativo no dispositivo '
            'controlado.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  void _showFilesSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
        child: _SimpleFilesSheet(
          serverModel: gFFI.serverModel,
          initialId: _idController.text,
          onConnectFiles: (id) {
            _idController.text = id;
            _connectWithId(id, files: true);
          },
          onChooseFolder: _chooseFolder,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Consumer<ServerModel>(
        builder: (context, serverModel, _) {
          final connected = serverModel.clients
              .where((c) => !c.disconnected && c.authorized)
              .toList();
          final pending = serverModel.clients
              .where((c) => !c.disconnected && !c.authorized)
              .toList();
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_showIntro) _buildIntro(context),
                if (serverModel.isStart)
                  _buildActiveBanner(context, serverModel, connected),
                if (!bind.isIncomingOnly()) _buildControlCard(context),
                if (!bind.isOutgoingOnly())
                  _buildAssistanceCard(context, serverModel),
                _buildDevicesCard(context, serverModel, connected, pending),
                _buildModules(context, serverModel),
                if (isAndroid) _buildPermissions(context, serverModel),
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => _showIntro = true),
                    child: const Text('Mostrar instruções'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, {required Widget child}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }

  Widget _cardTitle(BuildContext context, String text, {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: MyTheme.accent),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntro(BuildContext context) {
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.waving_hand_outlined, color: MyTheme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bem-vindo ao RustDesk Simple',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
              '1. Para receber assistência, toque em «Receber assistência» e confirme a partilha no Android.'),
          const SizedBox(height: 6),
          const Text(
              '2. Para ajudar alguém, introduza o ID dessa pessoa e toque em «Controlar dispositivo».'),
          const SizedBox(height: 6),
          const Text(
              '3. Cada sessão só começa depois de a pessoa aceitar no dispositivo dela.'),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _dismissIntro,
              child: const Text('Entendi'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveBanner(
      BuildContext context, ServerModel serverModel, List<Client> connected) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.withOpacity(0.08),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.red.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.screen_share, color: Colors.red),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Partilha de ecrã ativa',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(connected.isEmpty
                    ? 'A aguardar pedido de ligação autorizado.'
                    : '${connected.length} dispositivo(s) ligado(s).'),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: _confirmStop,
            child: const Text('Parar'),
          ),
        ],
      ),
    );
  }

  Widget _buildControlCard(BuildContext context) {
    final hasId = _idController.text.replaceAll(' ', '').trim().isNotEmpty;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(context, 'Controlar dispositivo',
              icon: Icons.computer_rounded),
          TextField(
            controller: _idController,
            keyboardType: TextInputType.text,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.go,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z _-]')),
            ],
            decoration: const InputDecoration(
              labelText: 'ID do dispositivo remoto',
              hintText: 'Introduza o ID',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.pin_outlined),
            ),
            onSubmitted: (_) => _connectFromField(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: hasId ? () => _connectFromField() : null,
            icon: const Icon(Icons.computer),
            label: const Text('Controlar dispositivo'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: hasId ? () => _connectFromField(files: true) : null,
            icon: const Icon(Icons.folder_open),
            label: const Text('Enviar ficheiros'),
          ),
        ],
      ),
    );
  }

  Widget _buildAssistanceCard(BuildContext context, ServerModel serverModel) {
    final id = serverModel.serverId.value.text.trim();
    final active = serverModel.isStart;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(context, 'Receber assistência',
              icon: Icons.support_agent_rounded),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('O seu ID',
                        style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 2),
                    Text(
                      id.isEmpty ? '...' : id,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: MyTheme.idColor,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copiar ID',
                icon: const Icon(Icons.copy_outlined),
                onPressed: id.isEmpty ? null : () => _copyId(id),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.circle,
                  size: 12, color: active ? Colors.green : Colors.grey),
              const SizedBox(width: 6),
              Text(active ? 'Partilha ativa' : 'Partilha inativa',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Cada ligação recebida tem de ser aceite por si em «Autorizar sessão».',
            style: TextStyle(fontSize: 12, color: MyTheme.darkGray),
          ),
          const SizedBox(height: 12),
          if (active)
            OutlinedButton.icon(
              onPressed: _confirmStop,
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Parar partilha'),
            )
          else
            FilledButton.icon(
              onPressed: _starting ? null : _startAssistance,
              icon: const Icon(Icons.screen_share_outlined),
              label: Text(_starting
                  ? 'A iniciar...'
                  : 'Receber assistência'),
            ),
        ],
      ),
    );
  }

  Widget _buildDevicesCard(BuildContext context, ServerModel serverModel,
      List<Client> connected, List<Client> pending) {
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(context, 'Dispositivos ligados',
              icon: Icons.devices_rounded),
          Row(
            children: [
              Icon(Icons.circle,
                  size: 12,
                  color: connected.isNotEmpty
                      ? Colors.green
                      : pending.isNotEmpty
                          ? Colors.orange
                          : Colors.grey),
              const SizedBox(width: 8),
              Expanded(
                child: Text(connected.isNotEmpty
                    ? '${connected.length} dispositivo(s) ligado(s)'
                    : pending.isNotEmpty
                        ? 'Pedido de ligação pendente'
                        : 'Nenhum dispositivo ligado'),
              ),
            ],
          ),
          if (pending.isEmpty && connected.isEmpty) ...[
            const SizedBox(height: 6),
            const Text(
              'Os dispositivos ligados e os pedidos de autorização aparecem aqui.',
              style: TextStyle(fontSize: 12, color: MyTheme.darkGray),
            ),
          ],
          for (final client in pending) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orange.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.orange.withOpacity(0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    client.name.isEmpty ? client.peerId : client.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(client.peerId,
                      style: const TextStyle(
                          fontSize: 12, color: MyTheme.darkGray)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () =>
                              serverModel.sendLoginResponse(client, true),
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Autorizar sessão'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () =>
                            serverModel.sendLoginResponse(client, false),
                        child: const Text('Recusar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          for (final client in connected) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.circle, size: 10, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(client.name.isEmpty ? client.peerId : client.name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        '${client.peerId}${client.isFileTransfer ? ' · Ficheiros' : ''}',
                        style: const TextStyle(
                            fontSize: 11, color: MyTheme.darkGray),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () async {
                    await bind.cmCloseConnection(connId: client.id);
                    await gFFI.invokeMethod(
                        'cancel_notification', client.id);
                    await serverModel.updateClientState();
                  },
                  icon: const Icon(Icons.call_end, size: 18),
                  label: const Text('Terminar'),
                ),
              ],
            ),
          ],
          if (pending.isEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: null,
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Autorizar sessão'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModules(BuildContext context, ServerModel serverModel) {
    final width = (MediaQuery.of(context).size.width - 24 - 16) / 3;
    final modules = <_ModuleData>[
      _ModuleData(
        icon: Icons.screen_share_outlined,
        label: 'Ecrã',
        onTap: _startAssistance,
      ),
      _ModuleData(
        icon: Icons.touch_app_outlined,
        label: 'Toque',
        onTap: () async => _openAccessibilitySettings(),
      ),
      _ModuleData(
        icon: Icons.apps_rounded,
        label: 'Apps',
        onTap: () async => _showAppsInfo(),
      ),
      _ModuleData(
        icon: Icons.folder_outlined,
        label: 'Ficheiros',
        onTap: () async => _showFilesSheet(),
      ),
      if (!bind.isOutgoingOnly())
        _ModuleData(
          icon: Icons.chat_bubble_outline,
          label: 'Chat',
          onTap: () async => widget.onOpenChat(),
        ),
      _ModuleData(
        icon: Icons.devices_other_rounded,
        label: 'Dispositivos',
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const SimpleDevicesPage(),
          ));
        },
      ),
    ];
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(context, 'Módulos', icon: Icons.widgets_outlined),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: modules
                .map((module) => SizedBox(
                      width: width,
                      child: Material(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => module.onTap(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(
                              children: [
                                Icon(module.icon, color: MyTheme.accent),
                                const SizedBox(height: 6),
                                Text(module.label,
                                    style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissions(BuildContext context, ServerModel serverModel) {
    final showNotif = androidVersion >= 33;
    final showOverlay = androidVersion >= 23;
    final showAudio = androidVersion >= 30;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(context, 'Permissões e preparação',
              icon: Icons.security_outlined),
          _permissionTile(
            context,
            title: 'Partilha de ecrã',
            ok: serverModel.isStart,
            description:
                'Mostra o ecrã a quem o ajuda. O Android pede sempre autorização ao iniciar.',
            actionLabel: serverModel.isStart ? 'Parar' : 'Iniciar',
            onAction: serverModel.isStart ? _confirmStop : _startAssistance,
          ),
          _permissionTile(
            context,
            title: 'Controlo remoto (Acessibilidade)',
            ok: serverModel.inputOk,
            description:
                'Permite que a pessoa autorizada toque e escreva no ecrã. Ative «RustDesk Input» nas definições de acessibilidade.',
            actionLabel: serverModel.inputOk ? null : 'Abrir definições',
            onAction: _openAccessibilitySettings,
          ),
          if (showNotif)
            _permissionTile(
              context,
              title: 'Notificações',
              ok: _notifGranted,
              description:
                  'Mostra o aviso de partilha e os pedidos de ligação.',
              actionLabel: _notifGranted
                  ? null
                  : _requested.contains(kAndroid13Notification)
                      ? 'Definições'
                      : 'Permitir',
              onAction: _requested.contains(kAndroid13Notification)
                  ? () async =>
                      AndroidPermissionManager.openNotificationSettings()
                  : _requestNotification,
            ),
          if (showOverlay)
            _permissionTile(
              context,
              title: 'Janela flutuante',
              ok: _overlayGranted,
              description:
                  'Mantém os controlos acessíveis durante uma chamada ou partilha. Opcional.',
              actionLabel: _overlayGranted ? null : 'Permitir',
              onAction: _openOverlaySettings,
            ),
          if (showAudio)
            _permissionTile(
              context,
              title: 'Microfone (áudio)',
              ok: _audioGranted,
              description:
                  'Permite partilhar o som do microfone quando o autoriza numa sessão.',
              actionLabel: _audioGranted
                  ? null
                  : _requested.contains(kRecordAudio)
                      ? 'Definições'
                      : 'Permitir',
              onAction: _requested.contains(kRecordAudio)
                  ? () async => AndroidPermissionManager.startAction(
                      kActionApplicationDetailsSettings)
                  : _requestAudio,
            ),
          _permissionTile(
            context,
            title: 'Transferência de ficheiros',
            ok: serverModel.fileOk,
            description:
                'Ativa o envio e receção de ficheiros nas sessões autorizadas.',
            actionLabel: serverModel.fileOk ? 'Desativar' : 'Ativar',
            onAction: () async {
              await serverModel.toggleFile();
              if (mounted) setState(() {});
            },
          ),
          _permissionTile(
            context,
            title: 'Pasta partilhada',
            ok: _folderConfigured,
            description:
                'Pasta que os dispositivos autorizados podem usar para transferir ficheiros.',
            actionLabel: _folderConfigured ? 'Alterar' : 'Escolher',
            onAction: _chooseFolder,
          ),
        ],
      ),
    );
  }

  Widget _permissionTile(
    BuildContext context, {
    required String title,
    required bool ok,
    required String description,
    String? actionLabel,
    Future<void> Function()? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 22,
            color: ok ? Colors.green : Colors.orange,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(description,
                    style:
                        const TextStyle(fontSize: 12, color: MyTheme.darkGray)),
              ],
            ),
          ),
          if (actionLabel != null)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onAction == null ? null : () async => await onAction(),
                child: Text(actionLabel),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModuleData {
  final IconData icon;
  final String label;
  final FutureOr<void> Function() onTap;

  _ModuleData({required this.icon, required this.label, required this.onTap});
}

class _SimpleFilesSheet extends StatefulWidget {
  final ServerModel serverModel;
  final String initialId;
  final ValueChanged<String> onConnectFiles;
  final Future<void> Function() onChooseFolder;

  const _SimpleFilesSheet({
    Key? key,
    required this.serverModel,
    required this.initialId,
    required this.onConnectFiles,
    required this.onChooseFolder,
  }) : super(key: key);

  @override
  State<_SimpleFilesSheet> createState() => _SimpleFilesSheetState();
}

class _SimpleFilesSheetState extends State<_SimpleFilesSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialId);
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final hasId = _controller.text.replaceAll(' ', '').trim().isNotEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ficheiros',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('Enviar ficheiros para outro dispositivo',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              keyboardType: TextInputType.text,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'ID do dispositivo remoto',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.pin_outlined),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: hasId
                  ? () {
                      final id =
                          _controller.text.replaceAll(' ', '').trim();
                      Navigator.of(context).pop();
                      widget.onConnectFiles(id);
                    }
                  : null,
              icon: const Icon(Icons.folder_open),
              label: const Text('Ligar e escolher ficheiros'),
            ),
            const Divider(height: 28),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Receber ficheiros'),
              subtitle: const Text(
                  'Permite que dispositivos autorizados enviem ficheiros para este dispositivo.'),
              value: widget.serverModel.fileOk,
              onChanged: (value) async {
                await widget.serverModel.toggleFile();
                if (mounted) setState(() {});
              },
            ),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.of(context).pop();
                await widget.onChooseFolder();
              },
              icon: const Icon(Icons.drive_folder_upload_outlined),
              label: const Text('Escolher pasta partilhada'),
            ),
          ],
        ),
      ),
    );
  }
}
