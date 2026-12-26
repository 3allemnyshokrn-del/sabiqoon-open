import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/quran_metadata.dart';

class SurahIndexDialog extends StatefulWidget {
  final void Function(int pageNumber) onSurahSelected;

  const SurahIndexDialog({super.key, required this.onSurahSelected});

  @override
  State<SurahIndexDialog> createState() => _SurahIndexDialogState();
}

class _SurahIndexDialogState extends State<SurahIndexDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<SurahMetadata> _filteredSurahs = List.from(QuranMetadata.surahs);

  void _filterSurahs(String query) {
    setState(() {
      _filteredSurahs = QuranMetadata.surahs.where((surah) {
        final nameNormalized = surah.name
            .replaceAll('أ', 'ا')
            .replaceAll('إ', 'ا')
            .replaceAll('آ', 'ا');
        final queryNormalized = query
            .replaceAll('أ', 'ا')
            .replaceAll('إ', 'ا')
            .replaceAll('آ', 'ا');
        return nameNormalized.contains(queryNormalized) ||
            surah.number.toString().contains(query);
      }).toList();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AlertDialog(
      insetPadding: MediaQuery.sizeOf(context).width < 360
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : null,
      backgroundColor: palette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'فهرس السور الكريمة',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: palette.text,
          fontFamily: 'Cairo',
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SizedBox(
        width: double.maxFinite,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              onChanged: _filterSurahs,
              style: TextStyle(color: palette.text),
              decoration: InputDecoration(
                hintText: 'ابحث باسم السورة أو رقمها...',
                hintStyle: TextStyle(color: palette.mutedText),
                prefixIcon: Icon(Icons.search, color: palette.accent),
                filled: true,
                fillColor: palette.cardAlt,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: _filteredSurahs.length,
                itemBuilder: (context, index) {
                  final surah = _filteredSurahs[index];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: CircleAvatar(
                      backgroundColor: palette.accent.withValues(alpha: .12),
                      radius: 16,
                      child: Text(
                        '${surah.number}',
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    title: Text(
                      'سورة ${surah.name}',
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: Text(
                      'صفحة ${surah.startPage}',
                      style: TextStyle(color: palette.mutedText, fontSize: 13),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSurahSelected(surah.startPage);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'إغلاق',
            style: TextStyle(color: palette.accent, fontSize: 15),
          ),
        ),
      ],
    );
  }
}
