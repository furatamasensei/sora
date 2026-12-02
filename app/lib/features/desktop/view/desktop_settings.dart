// The computer's own sections of the settings page: the glasses' USB link, the assistant, WiFi and Bluetooth.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:sora/src/bindings/bindings.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/l10n/l10n.dart';
import 'package:sora/l10n/native_text.dart';

class UsbSection extends StatefulWidget {
  const UsbSection(this.e, {super.key});
  final DesktopEngine e;

  @override
  State<UsbSection> createState() => UsbSectionState();
}

class UsbSectionState extends State<UsbSection> {
  String? _port;

  @override
  Widget build(BuildContext context) {
    final v = widget.e.raw;
    if (v == null) return const SizedBox.shrink();
    final port = _port ?? (v.port.isNotEmpty ? v.port : v.ports.firstOrNull);
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.infoText.isNotEmpty) Text(nativeText(context.l10n, v.infoText)),
        if (v.infoHint.isNotEmpty) Text(nativeText(context.l10n, v.infoHint), style: small),
        Text(nativeText(context.l10n, v.presenceText)),
        if (v.presenceHint.isNotEmpty) Text(nativeText(context.l10n, v.presenceHint), style: small),
        if (v.corrupt > 0) Text('${v.corrupt} paket rusak', style: small),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<String>(
              value: v.ports.contains(port) ? port : null,
              hint: const Text('Port'),
              items: [for (final p in v.ports) DropdownMenuItem(value: p, child: Text(p))],
              onChanged: (p) => setState(() => _port = p),
            ),
            IconButton(
              tooltip: 'Muat ulang port',
              icon: const Icon(TablerIcons.refresh),
              onPressed: () => UiCommandRefreshPorts().sendSignalToRust(),
            ),
            if (v.connected)
              OutlinedButton(onPressed: () => UiCommandDisconnect().sendSignalToRust(), child: const Text('Putuskan'))
            else
              FilledButton(
                onPressed: port == null ? null : () => UiCommandConnect(port: port).sendSignalToRust(),
                child: const Text('Sambungkan'),
              ),
            OutlinedButton(onPressed: () => UiCommandResetBoard().sendSignalToRust(), child: const Text('Reset board')),
            OutlinedButton(
              onPressed: () => UiCommandLook(secs: 10).sendSignalToRust(),
              child: Text(v.camAwake ? 'Kamera aktif' : 'Nyalakan kamera 10 dtk'),
            ),
          ],
        ),
      ],
    );
  }
}

class AssistantSection extends StatelessWidget {
  const AssistantSection(this.e, {super.key});
  final DesktopEngine e;

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.costText.isNotEmpty) Text(nativeText(context.l10n, v.costText)),
        if (v.standalone.isNotEmpty)
          Text('Mode mandiri kacamata: ${v.standalone}', style: Theme.of(context).textTheme.bodySmall),
        OutlinedButton(onPressed: () => UiCommandReloadEnv().sendSignalToRust(), child: const Text('Muat ulang .env')),
      ],
    );
  }
}

class WifiSection extends StatelessWidget {
  const WifiSection(this.e, {super.key});
  final DesktopEngine e;

  Future<void> _connect(BuildContext context, String ssid) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ssid),
        content: TextField(
          controller: pass,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Password'),
          onSubmitted: (_) => Navigator.pop(c, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sambungkan')),
        ],
      ),
    );
    if (ok == true) UiCommandWifiConnect(ssid: ssid, password: pass.text).sendSignalToRust();
    pass.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.wifiText.isNotEmpty) Text(nativeText(context.l10n, v.wifiText)),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: v.wifiScanning ? null : () => UiCommandWifiScan().sendSignalToRust(),
              child: Text(v.wifiScanning ? 'Memindai…' : 'Pindai WiFi'),
            ),
            OutlinedButton(
              onPressed: () => UiCommandWifiDisconnect().sendSignalToRust(),
              child: const Text('Putuskan WiFi'),
            ),
          ],
        ),
        for (final ap in v.aps)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(TablerIcons.wifi),
            title: Text(ap.ssid.isEmpty ? '(tersembunyi)' : ap.ssid),
            subtitle: Text('${ap.rssi} dBm · ch ${ap.channel} · ${ap.auth} · ${ap.bssid}'),
            onTap: ap.ssid.isEmpty ? null : () => _connect(context, ap.ssid),
          ),
      ],
    );
  }
}

class BleSection extends StatelessWidget {
  const BleSection(this.e, {super.key});
  final DesktopEngine e;

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Advertise'),
          value: v.bleAdv,
          onChanged: (on) => UiCommandBleAdvertise(on: on).sendSignalToRust(),
        ),
        OutlinedButton(
          onPressed: v.bleScanning ? null : () => UiCommandBleScan().sendSignalToRust(),
          child: Text(v.bleScanning ? 'Memindai…' : 'Pindai Bluetooth'),
        ),
        for (final d in v.ble)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(TablerIcons.bluetooth),
            title: Text(d.name.isEmpty ? d.addr : d.name),
            subtitle: Text('${d.addr} · ${d.rssi} dBm'),
          ),
      ],
    );
  }
}
