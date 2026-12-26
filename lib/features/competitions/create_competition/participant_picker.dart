// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../create_competition_screen.dart';

/// Choosing the participants.
extension _ParticipantPicker on _CreateCompetitionScreenState {
  Future<void> _loadLinkedStudents(String? assistantUid) async {
    if (assistantUid == null || assistantUid.isEmpty) return;
    setState(() => _studentsLoading = true);
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('assistants', arrayContains: assistantUid)
          .get();
      if (!mounted) return;
      final students = snapshot.docs
          .map(
            (doc) => <String, String>{
              'uid': doc.id,
              'name':
                  (doc.data()['fullName'] ?? doc.data()['username'] ?? 'طالب')
                      .toString(),
            },
          )
          .toList();
      setState(() {
        _linkedStudents = students;
        _selectedStudentIds = students
            .map((student) => student['uid']!)
            .toSet();
      });
    } catch (error) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text('تعذر تحميل قائمة الطلاب: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _studentsLoading = false);
    }
  }

  Future<void> _showParticipantPicker() async {
    final searchController = TextEditingController();
    var pendingSelection = Set<String>.of(_selectedStudentIds);
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final query = searchController.text.trim().toLowerCase();
            final visibleStudents = _linkedStudents.where((student) {
              return query.isEmpty ||
                  student['name']!.toLowerCase().contains(query);
            }).toList();
            final allSelected =
                _linkedStudents.isNotEmpty &&
                pendingSelection.length == _linkedStudents.length;
            return AlertDialog(
              backgroundColor: AppPalette.of(context).card,
              title: Text(
                'اختيار المشاركين',
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontFamily: 'Cairo',
                ),
              ),
              content: SizedBox(
                width: 420,
                height: 460,
                child: Column(
                  children: [
                    TextField(
                      controller: searchController,
                      onChanged: (_) => setDialogState(() {}),
                      style: TextStyle(color: AppPalette.of(context).text),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الطالب',
                        hintStyle: TextStyle(
                          color: AppPalette.of(context).mutedText,
                        ),
                        prefixIcon: Icon(
                          Icons.search,
                          color: AppPalette.of(context).accent,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: allSelected,
                      onChanged: (value) {
                        setDialogState(() {
                          pendingSelection = value == true
                              ? _linkedStudents
                                    .map((student) => student['uid']!)
                                    .toSet()
                              : <String>{};
                        });
                      },
                      title: Text(
                        'إضافة كل الطلاب',
                        style: TextStyle(
                          color: AppPalette.of(context).accent,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      activeColor: AppPalette.of(context).accent,
                      checkColor: AppPalette.of(context).onAccent,
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: visibleStudents.length,
                        itemBuilder: (context, index) {
                          final student = visibleStudents[index];
                          final uid = student['uid']!;
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: pendingSelection.contains(uid),
                            onChanged: (value) {
                              setDialogState(() {
                                if (value == true) {
                                  pendingSelection.add(uid);
                                } else {
                                  pendingSelection.remove(uid);
                                }
                              });
                            },
                            title: Text(
                              student['name']!,
                              style: TextStyle(
                                color: AppPalette.of(context).text,
                                fontFamily: 'Cairo',
                              ),
                            ),
                            activeColor: AppPalette.of(context).accent,
                            checkColor: AppPalette.of(context).onAccent,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'تم',
                    style: TextStyle(color: AppPalette.of(context).accent),
                  ),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      searchController.dispose();
    }
    if (mounted) setState(() => _selectedStudentIds = pendingSelection);
  }

  Widget _buildParticipantPicker() {
    final count = _selectedStudentIds.length;
    final total = _linkedStudents.length;
    return InkWell(
      onTap: _studentsLoading || _linkedStudents.isEmpty
          ? null
          : _showParticipantPicker,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppPalette.of(context).card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppPalette.of(context).border),
        ),
        child: Row(
          children: [
            Icon(Icons.group_outlined, color: AppPalette.of(context).accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'المشاركون من طلابي',
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
            Text(
              _studentsLoading
                  ? 'جارٍ التحميل...'
                  : total == 0
                  ? 'لا يوجد طلاب'
                  : '$count من $total',
              style: TextStyle(
                color: AppPalette.of(context).accent,
                fontSize: 12,
                fontFamily: 'Cairo',
              ),
            ),
            if (!_studentsLoading && total > 0) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_left, color: AppPalette.of(context).mutedText),
            ],
          ],
        ),
      ),
    );
  }
}
