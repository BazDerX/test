import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/photo_geometry.dart';

typedef PhotoSettings = ({
  double? width,
  double? length,
  PhotoCalibration calibration,
});

class PhotoCalibrationScreen extends StatefulWidget {
  const PhotoCalibrationScreen({
    super.key,
    required this.photo,
    required this.aspect,
    required this.settings,
  });
  final Uint8List photo;
  final double aspect;
  final PhotoSettings settings;
  @override
  State<PhotoCalibrationScreen> createState() => _CalibrationState();
}

class _CalibrationState extends State<PhotoCalibrationScreen> {
  late final initial = widget.settings.calibration;
  late final fields = [
    widget.settings.width,
    widget.settings.length,
    initial.refWidth,
    initial.refDepth,
    initial.left,
    initial.rear,
  ].map((v) => TextEditingController(text: v?.toString())).toList();
  late double fov = initial.fov, height = initial.height, tilt = initial.tilt;
  late bool calibrate = initial.points.isNotEmpty;
  late final points = [...initial.points];
  String? error;
  int? dragging;

  @override
  void dispose() {
    for (final f in fields) {
      f.dispose();
    }
    super.dispose();
  }

  double? number(int i) {
    final value = fields[i].text.trim().replaceAll(',', '.');
    if (value.isEmpty) return null;
    final n = double.tryParse(value);
    if (n == null || !n.isFinite || n < (i < 4 ? 0.1 : 0) || n > 50) {
      throw const FormatException('Хэмжээг метрээр зөв оруулна уу.');
    }
    return n;
  }

  void apply() {
    try {
      final w = number(0), d = number(1);
      if ((w == null) != (d == null) ||
          (calibrate && (w == null || points.length != 4))) {
        throw const FormatException(
          'Өрөөний хоёр хэмжээг оруулна уу. Тохируулга хийх бол 4 буланг тэмдэглэнэ үү.',
        );
      }
      final rw = calibrate ? number(2) : null,
          rd = calibrate ? number(3) : null;
      if ((rw == null) != (rd == null)) {
        throw const FormatException('Тэгш өнцөгтийн хоёр хэмжээг оруулна уу.');
      }
      final c = PhotoCalibration(
        fov: fov,
        height: height,
        tilt: tilt,
        points: calibrate ? [...points] : [],
        refWidth: rw,
        refDepth: rd,
        left: rw == null ? null : number(4),
        rear: rd == null ? null : number(5),
      );
      PhotoCamera(widget.aspect, c, roomWidth: w, roomDepth: d);
      Navigator.pop<PhotoSettings>(context, (
        width: w,
        length: d,
        calibration: c,
      ));
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  Widget pair(int i, String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        for (final j in [i, i + 1]) ...[
          if (j != i) const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: fields[j],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: j == i ? a : b,
                suffixText: 'м',
                isDense: true,
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget slider(
    String name,
    double v,
    double min,
    double max,
    ValueChanged<double> set,
  ) => Row(
    children: [
      SizedBox(width: 148, child: Text(name)),
      Expanded(
        child: Slider(
          min: min,
          max: max,
          value: v,
          onChanged: (value) => setState(() => set(value)),
        ),
      ),
    ],
  );

  Widget reference() => AspectRatio(
    aspectRatio: widget.aspect,
    child: LayoutBuilder(
      builder: (_, constraints) {
        final size = constraints.biggest;
        Offset unit(Offset p) => Offset(
          (p.dx / size.width).clamp(0, 1),
          (p.dy / size.height).clamp(0, 1),
        );
        Offset pixel(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
        return GestureDetector(
          onTapUp: (e) {
            if (points.length < 4) {
              setState(() => points.add(unit(e.localPosition)));
            }
          },
          onPanDown: (e) {
            dragging = null;
            for (var i = 0; i < points.length; i++) {
              if ((pixel(points[i]) - e.localPosition).distance < 26) {
                dragging = i;
              }
            }
          },
          onPanUpdate: (e) {
            if (dragging != null) {
              setState(() => points[dragging!] = unit(e.localPosition));
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(widget.photo, fit: BoxFit.contain),
              CustomPaint(painter: _FloorOutline(points.map(pixel).toList())),
              for (var i = 0; i < points.length; i++)
                Positioned(
                  left: pixel(points[i]).dx - 12,
                  top: pixel(points[i]).dy - 12,
                  child: CircleAvatar(
                    radius: 12,
                    backgroundColor: const Color(0xff205443),
                    foregroundColor: Colors.white,
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Өрөөний хэмжилт'),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            for (final f in fields) {
              f.clear();
            }
            points.clear();
            calibrate = false;
            const defaults = PhotoCalibration();
            fov = defaults.fov;
            height = defaults.height;
            tilt = defaults.tilt;
            error = null;
          }),
          child: const Text('Хэвийн болгох'),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Хэмжээгүй бол хоосон үлдээнэ үү. Нэг зурагнаас камерын байрлал, бодит хэмжээг зөвхөн ойролцоолно.',
              ),
              pair(0, 'Өргөн', 'Урт'),
              slider(
                'Харах өнцөг ≈ ${fov.round()}°',
                fov,
                35,
                105,
                (v) => fov = v,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Шалны 4 цэгээр тохируулах'),
                value: calibrate,
                onChanged: (v) => setState(() => calibrate = v),
              ),
              if (!calibrate) ...[
                slider(
                  'Камер ${height.toStringAsFixed(2)} м',
                  height,
                  .5,
                  2.6,
                  (v) => height = v,
                ),
                slider('Доош ${tilt.round()}°', tilt, -5, 42, (v) => tilt = v),
                const Text(
                  'Анхны тооцоонд камерыг өрөөний урд талын голд байрлуулна. Өөрчлөлтийг хадгалахаас өмнө өрөөндөө шалгаарай.',
                ),
              ] else ...[
                const Text(
                  'Өөрт ойр зүүн → ойр баруун → хол баруун → хол зүүн. Шалан дээрх тэгш өнцөгтийн булан бүрийг товшоод чирж засна уу.',
                ),
                const SizedBox(height: 8),
                reference(),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: points.isEmpty
                        ? null
                        : () => setState(() => points.removeLast()),
                    icon: const Icon(Icons.undo),
                    label: const Text('Цэг буцаах'),
                  ),
                ),
                const Text(
                  'Бүх булан харагдахгүй бол хэмжсэн жижиг тэгш өнцөгт ашиглана уу. Хоосон бол бүтэн шалыг ашиглана.',
                ),
                pair(2, 'Лавлах өргөн', 'Лавлах урт'),
                const Text(
                  'Лавлах хэсгийн хананаас зай. Хоосон бол өрөөний төвд гэж тооцно.',
                ),
                pair(4, 'Зүүн хананаас', 'Арын хананаас'),
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(onPressed: apply, child: const Text('Хэрэглэх')),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FloorOutline extends CustomPainter {
  _FloorOutline(this.points);
  final List<Offset> points;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = Path()..addPolygon(points, points.length == 4);
    if (points.length == 4) {
      canvas.drawPath(path, Paint()..color = const Color(0x443eaf81));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_FloorOutline old) => true;
}
