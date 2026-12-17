import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../car/car_mode.dart';
import '../../theme/themes.dart';
import '../widgets/common.dart';
import 'car_mode_screen.dart';

/// Car mode settings: open it now, and pick the car's Bluetooth so it opens
/// by itself when you get in (while MijWiz is open).
class CarSettingsScreen extends StatefulWidget {
  const CarSettingsScreen({super.key});

  @override
  State<CarSettingsScreen> createState() => _CarSettingsScreenState();
}

class _CarSettingsScreenState extends State<CarSettingsScreen> {
  List<String>? _connected;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    final l = await CarMode.connectedBluetooth();
    if (mounted) setState(() => _connected = l);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final car = context.watch<CarMode>();
    return PageScaffold(
      title: 'وضع السيارة',
      body: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'للسيارات اللي ما فيها أندرويد أوتو: شاشة التلفون بتصير مشغّل كبير بأزرار كبيرة، '
            'والشاشة بتضل شاعلة. اسحب يمين أو يسار للأغنية الجاية أو اللي قبلها.',
            style: TextStyle(color: t.muted, height: 1.6),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            icon: const Icon(Icons.directions_car_rounded),
            label: const Text('افتح وضع السيارة'),
            onPressed: () => openCarMode(context),
          ),
        ),
        const Divider(),
        SwitchListTile(
          title: const Text('يفتح لحاله بالسيارة'),
          subtitle: Text(car.device == null
              ? 'اختار بلوتوث السيارة تحت'
              : 'لما يتصل «${car.device}» والتطبيق مفتوح'),
          value: car.autoOpen && car.device != null,
          onChanged: car.device == null ? null : car.setAutoOpen,
        ),
        ListTile(
          title: const Text('بلوتوث السيارة'),
          subtitle: Text(car.device ?? 'مش محدد'),
          trailing: car.device == null
              ? null
              : TextButton(onPressed: () => car.setDevice(null), child: const Text('شيله')),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(children: [
            Expanded(child: Text('متصل هلأ', style: TextStyle(color: t.muted))),
            IconButton(tooltip: 'حدّث', icon: const Icon(Icons.refresh), onPressed: _scan),
          ]),
        ),
        if (_connected == null)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_connected!.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('ما في بلوتوث متصل. اتصل بالسيارة واضغط حدّث.', style: TextStyle(color: t.muted)),
          )
        else
          for (final name in _connected!)
            ListTile(
              leading: const Icon(Icons.bluetooth_audio),
              title: Text(name),
              trailing: car.device == name
                  ? Icon(Icons.check_circle, color: t.accent)
                  : TextButton(onPressed: () => car.setDevice(name), child: const Text('هاي السيارة')),
            ),
      ]),
    );
  }
}
