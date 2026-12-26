// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../admin_screen.dart';

/// Page coordinates editor.
extension _AdminPageLayout on _AdminScreenState {
  void _openCoordinateSelector() {
    // Initialize based on Madina first
    bool isMadina = true;
    double topPercent = double.tryParse(_topController.text) ?? 0.0;
    double leftPercent = double.tryParse(_leftController.text) ?? 0.0;
    double widthPercent = double.tryParse(_widthController.text) ?? 100.0;
    double heightPercent = double.tryParse(_heightController.text) ?? 100.0;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) {
          final palette = AppPalette.of(context);
          String imageUrl = isMadina
              ? _imageMadinaController.text.trim()
              : _imageShamraliController.text.trim();

          return AlertDialog(
            title: Column(
              children: [
                const Text(
                  "تحديد منطقة الآيات بصرياً",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                // Mushaf Toggle
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  children: [
                    ChoiceChip(
                      label: const Text("مصحف المدينة"),
                      selected: isMadina,
                      selectedColor: palette.brown,
                      checkmarkColor: palette.onAccent,
                      labelStyle: TextStyle(
                        color: isMadina ? palette.onAccent : palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setStateDialog(() {
                            isMadina = true;
                            topPercent =
                                double.tryParse(_topController.text) ?? 0.0;
                            leftPercent =
                                double.tryParse(_leftController.text) ?? 0.0;
                            widthPercent =
                                double.tryParse(_widthController.text) ?? 100.0;
                            heightPercent =
                                double.tryParse(_heightController.text) ??
                                100.0;
                          });
                        }
                      },
                    ),
                    ChoiceChip(
                      label: const Text("مصحف الشمرلي"),
                      selected: !isMadina,
                      selectedColor: palette.info,
                      checkmarkColor: palette.onAccent,
                      labelStyle: TextStyle(
                        color: !isMadina ? palette.onAccent : palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setStateDialog(() {
                            isMadina = false;
                            topPercent =
                                double.tryParse(_topShamController.text) ?? 0.0;
                            leftPercent =
                                double.tryParse(_leftShamController.text) ??
                                0.0;
                            widthPercent =
                                double.tryParse(_widthShamController.text) ??
                                100.0;
                            heightPercent =
                                double.tryParse(_heightShamController.text) ??
                                100.0;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
            content: SizedBox(
              width: MediaQuery.of(context).size.width * 0.85,
              height:
                  MediaQuery.of(context).size.height *
                  0.78, // زيادة الارتفاع الكلي لتكبير الرؤية البصرية والتمرير بسهولة
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (imageUrl.isEmpty)
                      Container(
                        height: 200,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppPalette.of(context).cardAlt,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "يرجى كتابة رابط الصورة أو رقم الصفحة أولاً",
                          style: TextStyle(
                            color: AppPalette.of(context).danger,
                          ),
                        ),
                      )
                    else
                      // AspectRatio vertical page stack
                      Container(
                        constraints: BoxConstraints(
                          maxHeight:
                              MediaQuery.of(context).size.height *
                              0.48, // تكبير حجم الصفحة بأكثر من الضعف لقراءة محتواها وتحديد الحدود بوضوح تام
                        ),
                        child: AspectRatio(
                          aspectRatio: 0.65,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: AppPalette.of(context).border,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                return Stack(
                                  children: [
                                    Positioned.fill(
                                      child: Image.network(
                                        imageUrl,
                                        fit: BoxFit.fill,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Center(
                                                  child: Text(
                                                    "خطأ في تحميل الصورة",
                                                  ),
                                                ),
                                      ),
                                    ),
                                    // Bounding Box Highlight Overlay
                                    Positioned(
                                      top:
                                          constraints.maxHeight *
                                          (topPercent / 100),
                                      left:
                                          constraints.maxWidth *
                                          (leftPercent / 100),
                                      width:
                                          constraints.maxWidth *
                                          (widthPercent / 100),
                                      height:
                                          constraints.maxHeight *
                                          (heightPercent / 100),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: AppPalette.of(
                                            context,
                                          ).warning.withValues(alpha: 0.35),
                                          border: Border.all(
                                            color: AppPalette.of(
                                              context,
                                            ).warning,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 15),
                    // Precision Sliders arranged in a beautiful dual-column layout to fit completely on the screen
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              _buildSliderControl(
                                label: "أعلى (Top)",
                                value: topPercent,
                                color: AppPalette.of(context).warning,
                                onChanged: (val) =>
                                    setStateDialog(() => topPercent = val),
                                onNudge: (delta) => setStateDialog(
                                  () => topPercent = (topPercent + delta).clamp(
                                    0.0,
                                    100.0,
                                  ),
                                ),
                              ),
                              _buildSliderControl(
                                label: "يسار (Left)",
                                value: leftPercent,
                                color: AppPalette.of(context).accent,
                                onChanged: (val) =>
                                    setStateDialog(() => leftPercent = val),
                                onNudge: (delta) => setStateDialog(
                                  () => leftPercent = (leftPercent + delta)
                                      .clamp(0.0, 100.0),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            children: [
                              _buildSliderControl(
                                label: "العرض (Width)",
                                value: widthPercent,
                                color: AppPalette.of(context).info,
                                onChanged: (val) =>
                                    setStateDialog(() => widthPercent = val),
                                onNudge: (delta) => setStateDialog(
                                  () => widthPercent = (widthPercent + delta)
                                      .clamp(0.0, 100.0),
                                ),
                              ),
                              _buildSliderControl(
                                label: "الارتفاع (Height)",
                                value: heightPercent,
                                color: AppPalette.of(context).violet,
                                onChanged: (val) =>
                                    setStateDialog(() => heightPercent = val),
                                onNudge: (delta) => setStateDialog(
                                  () => heightPercent = (heightPercent + delta)
                                      .clamp(0.0, 100.0),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("إلغاء"),
              ),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    if (isMadina) {
                      _topController.text = topPercent.toStringAsFixed(1);
                      _leftController.text = leftPercent.toStringAsFixed(1);
                      _widthController.text = widthPercent.toStringAsFixed(1);
                      _heightController.text = heightPercent.toStringAsFixed(1);
                    } else {
                      _topShamController.text = topPercent.toStringAsFixed(1);
                      _leftShamController.text = leftPercent.toStringAsFixed(1);
                      _widthShamController.text = widthPercent.toStringAsFixed(
                        1,
                      );
                      _heightShamController.text = heightPercent
                          .toStringAsFixed(1);
                    }
                  });
                  Navigator.pop(context);
                  AppNotice.show(
                    context,
                    SnackBar(
                      content: Text(
                        "✅ تم تطبيق إحداثيات ${isMadina ? 'مصحف المدينة' : 'مصحف الشمرلي'}",
                      ),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: isMadina
                      ? AppPalette.of(context).brown
                      : AppPalette.of(context).info,
                  foregroundColor: AppPalette.of(context).onAccent,
                ),
                child: const Text("اعتماد الإحداثيات"),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSliderControl({
    required String label,
    required double value,
    required Color color,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onNudge,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              Text(
                "${value.toStringAsFixed(1)}%",
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline, size: 20),
                color: AppPalette.of(context).danger,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => onNudge(-0.5),
              ),
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: Slider(
                    value: value,
                    min: 0.0,
                    max: 100.0,
                    activeColor: color,
                    inactiveColor: color.withValues(alpha: 0.2),
                    onChanged: onChanged,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline, size: 20),
                color: AppPalette.of(context).success,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => onNudge(0.5),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
