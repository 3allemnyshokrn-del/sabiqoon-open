import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';

import '../../core/models/board.dart';
import '../../core/ui/app_notice.dart';
import '../../providers/auth_provider.dart';
import '../../providers/competition_provider.dart';
import '../boards/board_viewer_screen.dart';
import 'competition_details_screen.dart';

/// The competition and session ids carried by a competition request
/// notification: `compReq:<competitionId>_<sessionId>`.
typedef CompetitionRequestReference = ({
  String competitionId,
  String sessionId,
});

/// Parses `compReq:<competitionId>_<sessionId>` (written by
/// `CompetitionService.requestSession`). Firestore auto ids hold no `_`, so
/// the first `_` splits the two ids, as `isNotificationReferenceStale` does.
CompetitionRequestReference? parseCompetitionRequestReference(
  String? referenceId,
) {
  const prefix = 'compReq:';
  if (referenceId == null || !referenceId.startsWith(prefix)) return null;
  final rest = referenceId.substring(prefix.length);
  final split = rest.indexOf('_');
  if (split <= 0 || split == rest.length - 1) return null;
  final competitionId = rest.substring(0, split).trim();
  final sessionId = rest.substring(split + 1).trim();
  if (competitionId.isEmpty || sessionId.isEmpty) return null;
  return (competitionId: competitionId, sessionId: sessionId);
}

/// How long back stays blocked while the accept saves. Offline, the write
/// can stay queued indefinitely; the assistant must never be trapped.
const competitionRequestBackBlockLimit = Duration(seconds: 15);

/// After a saved accept, how long the session screen waits for the
/// competition type before opening anyway. Back stays blocked meanwhile, so
/// the assistant cannot lose the session they just accepted.
const competitionRequestTypeWait = Duration(seconds: 12);

/// What the request screen shows for the request it loaded.
enum CompetitionRequestView {
  /// Pending and open to this user: show the request and «قبول».
  canAccept,

  /// The current user sent this request.
  ownRequest,

  /// This user already accepted it and the session is running.
  acceptedByMe,

  /// Another verifier accepted it.
  takenByOther,

  /// Cancelled, completed, missing, or no longer readable.
  unavailable,
}

@visibleForTesting
CompetitionRequestView competitionRequestView(
  Map<String, dynamic>? data,
  String currentUid,
) {
  if (data == null) return CompetitionRequestView.unavailable;
  final status = data['status'] as String?;
  final studentId = (data['studentId'] as String? ?? '').trim();
  final verifierId = (data['verifierId'] as String? ?? '').trim();
  if (status == 'pending') {
    if (currentUid.isNotEmpty && studentId == currentUid) {
      return CompetitionRequestView.ownRequest;
    }
    return CompetitionRequestView.canAccept;
  }
  if (status == 'active') {
    if (currentUid.isNotEmpty && verifierId == currentUid) {
      return CompetitionRequestView.acceptedByMe;
    }
    return CompetitionRequestView.takenByOther;
  }
  return CompetitionRequestView.unavailable;
}

typedef CompetitionRequestAccept =
    Future<void> Function({
      required String competitionId,
      required String sessionId,
      required String verifierId,
    });

typedef CompetitionRequestBoardsLoader =
    Future<List<Board>> Function({
      required int startPage,
      required int endPage,
      Object? requiredPages,
    });

/// Arguments for the recitation screen opened after the accept.
typedef CompetitionRequestSessionArgs = ({
  String competitionId,
  String sessionId,
  String studentId,
  List<Board> boards,
  bool tilawahMode,
});

/// One competition recitation request, opened from its notification.
///
/// It reads that one session document (allowed for the student's current
/// assistants on an untargeted "my assistants" request, even when the
/// competition itself is private to them). It never needs the competition
/// document; when that is readable it only adds the title and the type.
class CompetitionRequestScreen extends StatefulWidget {
  final String competitionId;
  final String sessionId;
  final FirebaseFirestore? firestore;
  final String? currentUid;
  final CompetitionRequestAccept? acceptRequest;
  final CompetitionRequestBoardsLoader? loadBoards;
  final Widget Function(CompetitionRequestSessionArgs args)?
  sessionScreenBuilder;

  const CompetitionRequestScreen({
    super.key,
    required this.competitionId,
    required this.sessionId,
    this.firestore,
    this.currentUid,
    this.acceptRequest,
    this.loadBoards,
    this.sessionScreenBuilder,
  });

  @override
  State<CompetitionRequestScreen> createState() =>
      _CompetitionRequestScreenState();
}

class _CompetitionRequestScreenState extends State<CompetitionRequestScreen> {

  late final FirebaseFirestore _db =
      widget.firestore ?? FirebaseFirestore.instance;

  bool _loading = true;
  bool _accepting = false;
  // Set once the session screen was opened: the button stays disabled
  // through the route transition so a late tap cannot repeat the action.
  bool _navigated = false;
  // True only while the accept write is in flight: leaving then would leave
  // the request accepted with no session screen open.
  bool _saving = false;
  Timer? _savingCap;

  @override
  void dispose() {
    _savingCap?.cancel();
    super.dispose();
  }

  // The rules refused this user's accept of a still-pending request (for
  // example an assistant removed from the student): stop offering «قبول».
  bool _acceptRefused = false;
  Map<String, dynamic>? _session;
  String _studentName = '';
  String? _competitionTitle;
  String? _competitionType;
  bool _competitionVisible = false;
  Future<void>? _competitionLoad;

  String get _uid =>
      widget.currentUid ?? context.read<AuthProvider>().user?.uid ?? '';

  DocumentReference<Map<String, dynamic>> get _sessionRef => _db
      .collection('competitions')
      .doc(widget.competitionId)
      .collection('sessions')
      .doc(widget.sessionId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Map<String, dynamic>? session;
    try {
      // Server only: a cached copy could offer «قبول» on a request that was
      // cancelled or taken meanwhile. Offline, the request shows as
      // unavailable instead.
      final snapshot = await _sessionRef.get(
        const GetOptions(source: Source.server),
      );
      session = snapshot.exists ? snapshot.data() : null;
    } catch (error) {
      // A request that was accepted by someone else, cancelled or that this
      // user may no longer read (e.g. removed as assistant) is refused here.
      debugPrint('Competition request unavailable: $error');
      session = null;
    }
    if (!mounted) return;
    if (session == null) {
      setState(() {
        _session = null;
        _loading = false;
      });
      return;
    }

    // The competition read is optional and often refused: it must not hold
    // the request back. It only adds the title, the type and «عرض المنافسة».
    _competitionLoad ??= _loadCompetition();
    final studentId = (session['studentId'] as String? ?? '').trim();
    final studentName = await _loadStudentName(studentId);
    if (!mounted) return;
    setState(() {
      _session = session;
      _studentName = studentName;
      _loading = false;
    });
  }

  Future<String> _loadStudentName(String uid) async {
    if (uid.isEmpty) return 'مشارك';
    try {
      final profile = await _db.collection('publicProfiles').doc(uid).get();
      final data = profile.data();
      final fullName = (data?['fullName'] as String? ?? '').trim();
      if (fullName.isNotEmpty) return fullName;
      final username = (data?['username'] as String? ?? '').trim();
      if (username.isNotEmpty) return username;
    } catch (error) {
      debugPrint('Student profile unavailable: $error');
    }
    return 'مشارك';
  }

  /// Optional: a private competition stays hidden from an assistant who is
  /// not linked to its creator, and the request works without it.
  Future<void> _loadCompetition() async {
    try {
      final snapshot = await _db
          .collection('competitions')
          .doc(widget.competitionId)
          .get(const GetOptions(source: Source.server));
      final data = snapshot.data();
      if (!snapshot.exists || data == null || !mounted) return;
      final title = (data['title'] as String? ?? '').trim();
      setState(() {
        _competitionTitle = title.isEmpty ? null : title;
        _competitionType = data['type'] as String?;
        _competitionVisible = true;
      });
    } catch (_) {
      // Hidden private competition: the request works without it.
    }
  }

  /// Only older requests need the parent, which may be private.
  Future<bool> _tilawahMode(Map<String, dynamic> session) async {
    final type = session['competitionType'];
    if (type == 'recitation' || type == 'hifz') return type == 'recitation';
    final load = _competitionLoad;
    await load?.timeout(competitionRequestTypeWait, onTimeout: () {});
    return _competitionType == 'recitation';
  }

  Future<List<Board>> _boardsFor(Map<String, dynamic> session) {
    final startPage = (session['startPage'] as num?)?.toInt() ?? 0;
    final endPage = (session['endPage'] as num?)?.toInt() ?? 0;
    final requiredPages = session['requiredPages'];
    final loader = widget.loadBoards;
    if (loader != null) {
      return loader(
        startPage: startPage,
        endPage: endPage,
        requiredPages: requiredPages,
      );
    }
    return loadSessionBoards(
      _db,
      startPage: startPage,
      endPage: endPage,
      requiredPages: requiredPages,
    );
  }

  Widget _sessionScreen(CompetitionRequestSessionArgs args) {
    final builder = widget.sessionScreenBuilder;
    if (builder != null) return builder(args);
    return BoardViewerScreen(
      board: args.boards.first,
      partId: args.boards.first.partId,
      studentUid: args.studentId,
      sessionMode: true,
      isAssistantMode: true,
      sessionId: args.sessionId,
      competitionId: args.competitionId,
      defaultTilaawahMode: args.tilawahMode,
      allBoards: args.boards,
      requiredBoards: args.boards,
      currentBoardIndex: 0,
    );
  }

  Future<void> _openSession(Map<String, dynamic> session) async {
    if (_accepting || _navigated) return;
    setState(() => _accepting = true);
    try {
      await _openSessionOnce(session);
    } finally {
      if (mounted && !_navigated) setState(() => _accepting = false);
    }
  }

  Future<void> _openSessionOnce(Map<String, dynamic> session) async {
    final navigator = Navigator.of(context);
    final List<Board> boards;
    try {
      boards = await _boardsFor(session);
    } catch (error) {
      debugPrint('Competition session pages unavailable: $error');
      AppNotice.showGlobal(
        const SnackBar(content: Text('تعذّر فتح الجلسة. حاول مرة أخرى')),
      );
      return;
    }
    final tilawahMode = await _tilawahMode(session);
    // Leaving (exit animation) or left: do not open the session over the
    // previous screen.
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (boards.isEmpty) {
      AppNotice.showGlobal(
        const SnackBar(
          content: Text('عذرًا، لم نتمكن من جلب الصفحات المطلوبة'),
        ),
      );
      return;
    }
    final args = (
      competitionId: widget.competitionId,
      sessionId: widget.sessionId,
      studentId: (session['studentId'] as String? ?? '').trim(),
      boards: boards,
      tilawahMode: tilawahMode,
    );
    _navigated = true;
    navigator.pushReplacement(
      MaterialPageRoute(builder: (_) => _sessionScreen(args)),
    );
  }

  Future<void> _accept() async {
    final session = _session;
    if (_accepting || _navigated || session == null) return;
    final uid = _uid;
    if (uid.isEmpty) return;
    setState(() => _accepting = true);
    final navigator = Navigator.of(context);
    List<Board>? loadedBoards;
    try {
      final boards = await _boardsFor(session);
      loadedBoards = boards;
      // Left (or leaving: the exit animation keeps it mounted) before anything
      // was written: do not accept on the user's behalf.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      if (boards.isEmpty) {
        AppNotice.showGlobal(
          const SnackBar(
            content: Text('عذرًا، لم نتمكن من جلب الصفحات المطلوبة'),
          ),
        );
        return;
      }
      final accept =
          widget.acceptRequest ??
          context.read<CompetitionProvider>().acceptSession;
      setState(() => _saving = true);
      _savingCap?.cancel();
      _savingCap = Timer(competitionRequestBackBlockLimit, () {
        if (mounted) setState(() => _saving = false);
      });
      await accept(
        competitionId: widget.competitionId,
        sessionId: widget.sessionId,
        verifierId: uid,
      );
      // The write is saved: keep back blocked until the session opens; the
      // remaining wait is bounded by competitionRequestTypeWait.
      _savingCap?.cancel();
      final tilawahMode = await _tilawahMode(session);
      final args = (
        competitionId: widget.competitionId,
        sessionId: widget.sessionId,
        studentId: (session['studentId'] as String? ?? '').trim(),
        boards: boards,
        tilawahMode: tilawahMode,
      );
      _navigated = true;
      final route = MaterialPageRoute<void>(
        builder: (_) => _sessionScreen(args),
      );
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        navigator.pushReplacement(route);
      } else {
        // Left after the back limit while the accept was still saving. It
        // is saved now, the request is this assistant's and the student is
        // waiting: open the session rather than strand them outside it (the
        // notification that led here is removed by the accept).
        AppNotice.showGlobal(
          const SnackBar(content: Text('تم قبول الطلب، جارٍ فتح الجلسة')),
        );
        navigator.push(route);
      }
    } catch (error) {
      debugPrint('Competition request accept failed: $error');
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) {
        // Left after the back limit. If the accept was saved before a later
        // step failed, the session is this assistant's: still open it.
        await _openSessionAfterLeaving(navigator, session, loadedBoards, uid);
        return;
      }
      // Someone else may have taken it meanwhile: show its current state.
      setState(() => _loading = true);
      await _load();
      if (!mounted) return;
      final view = competitionRequestView(_session, uid);
      final current = _session;
      if (view == CompetitionRequestView.acceptedByMe && current != null) {
        // The accept was saved and a later step (e.g. the student's
        // notification) failed: carry on to the session as on success.
        await _openSessionOnce(current);
        return;
      }
      final refused =
          error is FirebaseException && error.code == 'permission-denied';
      if (view == CompetitionRequestView.canAccept && refused) {
        setState(() => _acceptRefused = true);
      }
      AppNotice.showGlobal(
        SnackBar(
          content: Text(
            view != CompetitionRequestView.canAccept
                ? 'هذا الطلب لم يعد متاحًا'
                : refused
                ? 'لا يمكنك قبول هذا الطلب'
                : 'تعذّر قبول الطلب. حاول مرة أخرى',
          ),
        ),
      );
    } finally {
      _savingCap?.cancel();
      if (mounted && !_navigated) {
        setState(() {
          _accepting = false;
          _saving = false;
        });
      }
    }
  }

  Future<void> _openSessionAfterLeaving(
    NavigatorState navigator,
    Map<String, dynamic> session,
    List<Board>? boards,
    String uid,
  ) async {
    if (boards == null || boards.isEmpty) return;
    try {
      final snapshot = await _sessionRef.get(
        const GetOptions(source: Source.server),
      );
      if (competitionRequestView(snapshot.data(), uid) !=
          CompetitionRequestView.acceptedByMe) {
        return;
      }
    } catch (_) {
      return;
    }
    final tilawahMode = await _tilawahMode(session);
    final args = (
      competitionId: widget.competitionId,
      sessionId: widget.sessionId,
      studentId: (session['studentId'] as String? ?? '').trim(),
      boards: boards,
      tilawahMode: tilawahMode,
    );
    _navigated = true;
    AppNotice.showGlobal(
      const SnackBar(content: Text('تم قبول الطلب، جارٍ فتح الجلسة')),
    );
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => _sessionScreen(args)),
    );
  }

  void _openCompetition() {
    // Push, not replace: if the competition became hidden meanwhile, back
    // still returns to this request.
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CompetitionDetailsScreen(
          competitionId: widget.competitionId,
          initialTabIndex: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Leaving while the accept is saving would strand the assistant: the
      // request is theirs but the session screen would never open.
      canPop: !_saving,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            leading: BackButton(
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).maybePop(),
            ),
            title: Text(
              'طلب تسميع منافسة',
              style: TextStyle(
                color: AppPalette.of(context).text,
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
          ),
          body: _loading
              ? const Center(
                  child: CircularProgressIndicator(),
                )
              : _body(context),
        ),
      ),
    );
  }

  Widget _message(String text, {IconData icon = Icons.info_outline}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppPalette.of(context).mutedText, size: 48),
            const SizedBox(height: 16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontFamily: 'Cairo',
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppPalette.of(context).text,
                side: BorderSide(color: AppPalette.of(context).border),
              ),
              child: const Text('رجوع', style: TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final session = _session;
    final view = competitionRequestView(session, _uid);
    if (session == null || view == CompetitionRequestView.unavailable) {
      return _message('هذا الطلب لم يعد متاحًا');
    }
    if (view == CompetitionRequestView.takenByOther) {
      return _message(
        'قبِل شخص آخر هذا الطلب',
        icon: Icons.check_circle_outline,
      );
    }

    final startPage = (session['startPage'] as num?)?.toInt();
    final endPage = (session['endPage'] as num?)?.toInt();
    final pages = session['requiredPages'];
    final pageCount = pages is List ? pages.whereType<num>().length : null;
    final rangeText = startPage == null || endPage == null
        ? 'غير محدد'
        : startPage == endPage
        ? 'الصفحة $startPage'
        : 'من الصفحة $startPage إلى الصفحة $endPage';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppPalette.of(context).card,
            border: Border.all(color: AppPalette.of(context).border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_competitionTitle != null) ...[
                _row('المنافسة', _competitionTitle!),
                const SizedBox(height: 10),
              ],
              _row('الطالب', _studentName),
              const SizedBox(height: 10),
              _row('الصفحات', rangeText),
              if (pageCount != null && pageCount > 0) ...[
                const SizedBox(height: 10),
                _row('عدد الصفحات المطلوبة', '$pageCount'),
              ],
              const SizedBox(height: 10),
              _row('الحالة', switch (view) {
                CompetitionRequestView.acceptedByMe => 'قبلتَ هذا الطلب',
                _ => 'بانتظار القبول',
              }),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (view == CompetitionRequestView.canAccept && _acceptRefused)
          Text(
            'لا يمكنك قبول هذا الطلب',
            key: Key('competitionRequestRefused'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
          ),
        if (view == CompetitionRequestView.canAccept && !_acceptRefused)
          ElevatedButton(
            key: const Key('competitionRequestAccept'),
            onPressed: _accepting ? null : _accept,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).accent,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: _accepting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppPalette.of(context).onAccent,
                    ),
                  )
                : Text(
                    'قبول',
                    style: TextStyle(
                      color: AppPalette.of(context).onAccent,
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
          ),
        if (view == CompetitionRequestView.acceptedByMe)
          ElevatedButton(
            key: const Key('competitionRequestContinue'),
            onPressed: _accepting ? null : () => _openSession(session),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).success,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(
              'متابعة الجلسة',
              style: TextStyle(
                color: AppPalette.of(context).onAccent,
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
        if (view == CompetitionRequestView.ownRequest)
          Text(
            'هذا طلبك، وهو بانتظار قبول مساعد',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
          ),
        if (_competitionVisible) ...[
          const SizedBox(height: 12),
          TextButton(
            key: const Key('competitionRequestOpenCompetition'),
            onPressed: _accepting ? null : _openCompetition,
            child: Text(
              'عرض المنافسة',
              style: TextStyle(color: AppPalette.of(context).accent, fontFamily: 'Cairo'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
            fontSize: 14,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: AppPalette.of(context).text,
              fontFamily: 'Cairo',
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
