// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../admin_screen.dart';

/// Private question keys, AI questions and tadabbur audio checks.
extension _AdminQuestionTools on _AdminScreenState {
  Future<void> _loadPrivateQuestionKeys(String boardDocId) async {
    try {
      final firestore = FirebaseFirestore.instance;
      final snapshots = await Future.wait([
        firestore.collection('tadabburAnswerKeys').doc(boardDocId).get(),
        firestore.collection('boards').doc(boardDocId).get(),
      ]);
      final keysSnapshot = snapshots[0];
      final boardSnapshot = snapshots[1];
      if (!mounted) return;
      final keysData = keysSnapshot.data();
      final boardData = boardSnapshot.data();
      final privateIndexes = keysData?['questions'];
      final publicQuestions = boardData?['questions'];
      if (keysSnapshot.exists && keysData?['schemaVersion'] != 1) {
        setState(() {
          _isLoadingPrivateQuestionKeys = false;
          _privateQuestionKeysLoadFailed = true;
        });
        return;
      }
      if (privateIndexes != null && privateIndexes is! List) {
        setState(() {
          _isLoadingPrivateQuestionKeys = false;
          _privateQuestionKeysLoadFailed = true;
        });
        return;
      }

      // Some older boards have only a subset of question categories migrated.
      // Fall back to public keys only when every legacy question still carries
      // an explicit, valid key; never trust Question.fromMap's default of zero.
      final privateList = privateIndexes is List ? privateIndexes : null;
      if ((privateList != null && privateList.length != _questions.length) ||
          (privateList == null &&
              (publicQuestions is! List ||
                  publicQuestions.length != _questions.length))) {
        setState(() {
          _isLoadingPrivateQuestionKeys = false;
          _privateQuestionKeysLoadFailed = true;
        });
        return;
      }

      final parsedIndexes = <int>[];
      for (var index = 0; index < _questions.length; index++) {
        final rawValue = privateList != null
            ? privateList[index]
            : (publicQuestions[index] is Map
                  ? (publicQuestions[index] as Map)['correctIndex']
                  : null);
        final options = _questions[index]['options'];
        if (rawValue is! num ||
            rawValue.toInt() != rawValue ||
            options is! List ||
            rawValue < 0 ||
            rawValue >= options.length) {
          setState(() {
            _isLoadingPrivateQuestionKeys = false;
            _privateQuestionKeysLoadFailed = true;
          });
          return;
        }
        parsedIndexes.add(rawValue.toInt());
      }

      if (privateList != null) {
        setState(() {
          for (var index = 0; index < _questions.length; index++) {
            _questions[index]['correctIndex'] = parsedIndexes[index];
          }
          _isLoadingPrivateQuestionKeys = false;
        });
      } else {
        // Legacy boards keep their answer index in the public question record
        // until the bounded migration callable is run by an administrator.
        setState(() => _isLoadingPrivateQuestionKeys = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPrivateQuestionKeys = false;
        _privateQuestionKeysLoadFailed = true;
      });
    }
  }

  Future<bool?> _probeTadabburAudio(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) return false;

    final client = http.Client();
    try {
      final response = await client
          .head(uri)
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 405 || response.statusCode == 501) {
        return await _probeTadabburAudioRange(uri);
      }
      if (response.statusCode >= 200 && response.statusCode < 400) {
        final contentType = response.headers['content-type']
            ?.split(';')
            .first
            .trim()
            .toLowerCase();
        if (contentType == null || contentType.isEmpty) {
          return await _probeTadabburAudioRange(uri);
        }
        return contentType.startsWith('audio/') ||
            contentType == 'application/octet-stream';
      }
      if (response.statusCode == 404 || response.statusCode == 410) {
        return false;
      }
      return null;
    } catch (_) {
      return await _probeTadabburAudioRange(uri);
    } finally {
      client.close();
    }
  }

  Future<bool?> _probeTadabburAudioRange(Uri uri) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', uri)..headers['Range'] = 'bytes=0-0';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 5));
      await response.stream.listen((_) {}).cancel();
      if (response.statusCode >= 200 && response.statusCode < 400) {
        final contentType = response.headers['content-type']
            ?.split(';')
            .first
            .trim()
            .toLowerCase();
        if (contentType == null || contentType.isEmpty) return null;
        return contentType.startsWith('audio/') ||
            contentType == 'application/octet-stream';
      }
      if (response.statusCode == 404 || response.statusCode == 410) {
        return false;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> _checkTadabburAudioAvailability() async {
    final page = int.tryParse(_pageNumberController.text.trim());
    if (page == null || page < 1 || page > 604) {
      AppNotice.show(
        context,
        const SnackBar(
          content: Text('أدخل رقم صفحة صحيحًا من 1 إلى 604 أولًا.'),
        ),
      );
      return;
    }
    final url = QuranLibrary.getExplanationUrl(page);
    setState(() => _isCheckingTadabburAudio = true);
    final result = await _probeTadabburAudio(url);
    if (!mounted) return;
    final status = result == true
        ? 'verified'
        : result == false
        ? 'unavailable'
        : 'unknown';
    setState(() {
      _isCheckingTadabburAudio = false;
      _tadabburAudioAvailability = {
        'status': status,
        'url': url,
        // The exact URL captures the configured base URL and its page version.
        'contentVersion': url,
        if (result != null) 'checkedAt': Timestamp.now(),
      };
    });
    final message = status == 'verified'
        ? 'تم التحقق من توفر صوت الشرح لهذه الصفحة.'
        : status == 'unavailable'
        ? 'رابط صوت الشرح غير متاح حاليًا؛ لن تُحتسب الصفحة بالصوت.'
        : 'تعذر التحقق من الرابط بسبب الشبكة أو إعدادات المصدر.';
    AppNotice.show(context, SnackBar(content: Text(message)));
  }

  void _addNewQuestion() {
    setState(() {
      _questions.add(<String, dynamic>{
        'second': 0,
        'question': '',
        'options': <String>['', ''],
        'correctIndex': 0,
        'isMandatory': true,
      });
    });
  }

  Future<void> _showAiPromptDialog() async {
    final configProvider = context.read<AppConfigProvider>();
    final savedPrompt = configProvider.settings.aiQuestionPrompt;

    final oldDefault =
        'استخرج 5 أسئلة اختيار من متعدد من هذا النص التدبري للقران الكريم ، الاسئلة يجب ان تركز على ترسيخ أهم رسائل الايات وارشاداتها لدى الطالب و ان تقيم مدى استيعابه لتلك الرسائل ، مستوى االاسئلة يتدرج في العمق من البسيط المباشر الى العميق ، يكون لكل سؤال 3 خيارات كحد أقصى، مع توزيع الاجابة الصحيحة بشكل عشوائي فتكون مرة الاولى و اخرى الثانية او الثالثة و هكذا ، مع تحديد الإجابة الصحيحة.';
    final newDefault =
        'استخرج 5 أسئلة اختيار من متعدد ،بتركيز تام على رسائل الله تعالى و هداياته و ارشاداته للعبد،  الاسئلة يجب ان تركز على ترسيخ  أهم رسائل الايات وارشاداتها لدى المتدبر و ان تقيم مدى استيعابه لتلك الرسائل وادراكه لها، فهي اسئلة تربوية لترسيخ التدبر و ادراك مراد الله  في المقام الاول و ليس الهدف منها التقييم فقط  ،  يكون لكل سؤال 3 خيارات كحد أقصى، مع توزيع الاجابة الصحيحة بشكل عشوائي فتكون مرة الاولى و اخرى الثانية او الثالثة و هكذا ، مع  تحديد الإجابة الصحيحة.';

    String promptText = savedPrompt;
    if (savedPrompt.trim() == oldDefault.trim() ||
        savedPrompt.trim().isEmpty ||
        savedPrompt.contains('مستوى االاسئلة يتدرج في العمق') ||
        savedPrompt.contains('لدى الطالب و ان تقيم مدى استيعابه')) {
      promptText = newDefault;
    }

    final TextEditingController promptController = TextEditingController(
      text: promptText,
    );

    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('🤖 توجيه الذكاء الاصطناعي'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'يمكنك تعديل التعليمات أدناه لتخصيص الأسئلة:',
                style: TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: promptController,
                maxLines: 4,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'اكتب توجيهك هنا...',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () async {
                final newPrompt = promptController.text.trim();
                if (newPrompt.isNotEmpty) {
                  final newSettings = configProvider.settings.copyWith(
                    aiQuestionPrompt: newPrompt,
                  );
                  await FirestoreService().updateGeneralSettings(newSettings);
                  if (context.mounted) {
                    configProvider.updateSettings(newSettings);
                  }
                }

                if (!context.mounted) return;
                Navigator.pop(context);
                _generateAiQuestions(promptController.text);
              },
              child: const Text('توليد الأسئلة الآن'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _generateAiQuestions(String prompt) async {
    final text = _tadabburTextController.text.trim();
    if (text.isEmpty) {
      AppNotice.show(
        context,
        const SnackBar(
          content: Text(
            'الرجاء إدخال "نص القراءة للتدبر" أولاً ليستخرج منه الذكاء الاصطناعي الأسئلة.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isGeneratingQuestions = true;
    });

    try {
      final questions = await SecureAiService.generateQuestions(
        prompt: prompt,
        explanationText: text,
      );

      setState(() {
        for (var q in questions) {
          _questions.add(<String, dynamic>{
            'question': q.questionText,
            'options': q.options,
            'correctIndex': q.correctIndex,
            'second': q.second,
            'isMandatory': false,
          });
        }
      });

      if (!mounted) return;
      AppNotice.show(
        context,
        SnackBar(content: Text('✅ تم توليد ${questions.length} أسئلة بنجاح!')),
      );
    } catch (e) {
      if (!mounted) return;
      AppNotice.show(context, SnackBar(content: Text('❌ خطأ: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _isGeneratingQuestions = false;
        });
      }
    }
  }
}
