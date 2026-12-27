import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../models/peer_model.dart';
import '../../models/platform_model.dart';
import '../../models/server_model.dart';

/// Lists devices connected to this phone and recently/favourite remote devices.
class SimpleDevicesPage extends StatefulWidget {
  const SimpleDevicesPage({Key? key}) : super(key: key);

  @override
  State<SimpleDevicesPage> createState() => _SimpleDevicesPageState();
}

class _SimpleDevicesPageState extends State<SimpleDevicesPage> {
  @override
  void initState() {
    super.initState();
    bind.mainLoadRecentPeers();
    bind.mainLoadFavPeers();
  }

  String _peerName(Peer peer) {
    if (peer.alias.isNotEmpty) return peer.alias;
    if (peer.username.isNotEmpty) return peer.username;
    if (peer.hostname.isNotEmpty) return peer.hostname;
    return peer.id;
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: const Text('Dispositivos'),
        ),
        body: Consumer<ServerModel>(
          builder: (context, serverModel, _) {
            final connected = serverModel.clients
                .where((c) => !c.disconnected && c.authorized)
                .toList();
            return AnimatedBuilder(
              animation: Listenable.merge(
                  [gFFI.recentPeersModel, gFFI.favoritePeersModel]),
              builder: (context, _) {
                final peersMap = <String, Peer>{};
                for (final peer in [
                  ...gFFI.favoritePeersModel.peers,
                  ...gFFI.recentPeersModel.peers,
                ]) {
                  if (peer.id.isNotEmpty && !peersMap.containsKey(peer.id)) {
                    peersMap[peer.id] = peer;
                  }
                }
                final peers = peersMap.values.toList();
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  children: [
                    _sectionTitle(context, 'Ligados a este dispositivo'),
                    if (connected.isEmpty)
                      _emptyText('Nenhum dispositivo ligado de momento.')
                    else
                      ...connected.map((client) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(Icons.link),
                              title: Text(client.name.isEmpty
                                  ? client.peerId
                                  : client.name),
                              subtitle: Text(
                                  '${client.peerId} · Ligado${client.isFileTransfer ? ' · Ficheiros' : ''}'),
                              trailing: IconButton(
                                tooltip: 'Terminar sessão',
                                icon: const Icon(Icons.call_end,
                                    color: Colors.redAccent),
                                onPressed: () async {
                                  await bind.cmCloseConnection(
                                      connId: client.id);
                                  await gFFI.invokeMethod(
                                      'cancel_notification', client.id);
                                  await gFFI.serverModel.updateClientState();
                                },
                              ),
                            ),
                          )),
                    const SizedBox(height: 8),
                    _sectionTitle(context, 'Dispositivos recentes e favoritos'),
                    if (peers.isEmpty)
                      _emptyText(
                          'Ainda não existem dispositivos guardados. Ligue-se a um dispositivo pelo ID na página inicial.')
                    else
                      ...peers.map((peer) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  const Icon(Icons.devices_other),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(_peerName(peer),
                                            style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w600)),
                                        const SizedBox(height: 2),
                                        Text(peer.id,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Controlar dispositivo',
                                    icon: const Icon(Icons.computer),
                                    onPressed: () async {
                                      await connect(context, peer.id);
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Enviar ficheiros',
                                    icon: const Icon(Icons.folder_open),
                                    onPressed: () async {
                                      await connect(context, peer.id,
                                          isFileTransfer: true);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          )),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _emptyText(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Text(text, style: const TextStyle(color: MyTheme.darkGray)),
    );
  }
}
