import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';

import '../../core/utils/password_account.dart';

const passwordLoginLabel = 'لديّ حساب';
const passwordSignupLabel = 'إنشاء حساب';

const _usernameLabel = 'اسم المستخدم';
const _passwordLabel = 'كلمة السر';
const _gmailLabel = 'الجيميل (اختياري)';
const _recoveryNotice =
    'إضافة الجيميل اختيارية، وهي الطريقة الوحيدة لاسترجاع كلمة السر إذا نسيتها. '
    'يجب ألا يكون الجيميل مستخدمًا في حساب آخر على التطبيق.';
const _gmailInUse =
    'هذا الجيميل مستخدم بالفعل في حساب آخر على التطبيق. اكتب جيميل مختلفًا، '
    'أو احذفه واترك الخانة فارغة.';
const _usernameInUse =
    'اسم المستخدم هذا مسجّل بالفعل. إذا كان حسابك، اضغط «إلغاء» ثم «لدي حساب» '
    'للدخول، أو اختر اسم مستخدم آخر.';
const _wrongCredentials = 'بيانات الدخول غير صحيحة. تأكد منها وحاول مرة أخرى.';
const _usernameLoginHint = 'الحساب المسجّل بالجيميل يدخل باستخدام الجيميل.';
const _recoveryGmail =
    'لاسترجاع كلمة السر، أدخل الجيميل الذي استخدمته عند التسجيل.';
const _resetConfirmation =
    'إذا كان الجيميل مرتبطًا بحساب، سيصلك رابط إعادة تعيين كلمة السر.';
const _tryAgain = 'تعذرت العملية. حاول مرة أخرى.';
const _connectionStalled =
    'الاتصال بالخادم لا يستجيب. اقفل التطبيق تمامًا وافتحه، أو بدّل بين الواي فاي '
    'وبيانات الهاتف، ثم حاول مرة أخرى.';
// Firebase waits for its app-verification token without a deadline of its own.
const _serverDeadline = Duration(seconds: 30);
const _fixFields = 'راجع هذا الحقل ثم أعد المحاولة.';
const _cancel = 'إلغاء';

typedef RegistrationData = ({
  String fullName,
  String username,
  String gender,
  bool isPublicAssistant,
  String quranicCv,
  String? password,
  String gmail,
});

class PasswordLoginDialog extends StatefulWidget {
  final Future<bool> Function(String email, String password) signIn;
  final Future<void> Function(String gmail) resetPassword;

  const PasswordLoginDialog({
    super.key,
    required this.signIn,
    required this.resetPassword,
  });

  @override
  State<PasswordLoginDialog> createState() => _PasswordLoginDialogState();
}

class _PasswordLoginDialogState extends State<PasswordLoginDialog> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    final identifier = _identifier.text.trim();
    if (identifier.isEmpty || _password.text.isEmpty) {
      setState(() => _message = 'أدخل اسم المستخدم أو الجيميل وكلمة السر.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final registered = await widget.signIn(
        passwordLoginEmail(identifier),
        _password.text,
      );
      if (mounted) Navigator.of(context).pop(registered);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = identifier.contains('@')
              ? _wrongCredentials
              : '$_wrongCredentials $_usernameLoginHint';
        });
      }
    }
  }

  Future<void> _reset() async {
    if (_busy) return;
    final gmail = _identifier.text.trim().toLowerCase();
    if (!isGmailAddress(gmail)) {
      setState(() => _message = _recoveryGmail);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.resetPassword(gmail);
    } catch (_) {
      // Keep the result identical for addresses Firebase does not recognize.
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = _resetConfirmation;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text(passwordLoginLabel),
      scrollable: true,
      content: Column(
        spacing: 10,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('password-login-identifier'),
            controller: _identifier,
            enabled: !_busy,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            decoration: const InputDecoration(
              labelText: 'اسم المستخدم أو الجيميل',
            ),
          ),
          _PasswordField(
            key: const Key('password-login-secret'),
            controller: _password,
            enabled: !_busy,
            onSubmitted: (_) => _signIn(),
          ),
          TextButton(
            onPressed: _busy ? null : _reset,
            child: const Text('نسيت كلمة السر؟'),
          ),
          if (_message != null) _FormMessage(_message!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text(_cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _signIn,
          child: const Text('دخول'),
        ),
      ],
    ),
  );
}

class RegistrationDialog extends StatefulWidget {
  final String? initialFullName;
  final String? loginUsername;
  final bool createPasswordAccount;

  /// Asks the server once whether a username is free, and with `suggest`
  /// for free alternatives to a taken one.
  final Future<UsernameCheck> Function(String username, bool suggest)
  checkUsername;
  final Future<void> Function(RegistrationData data) register;

  const RegistrationDialog({
    super.key,
    this.initialFullName,
    this.loginUsername,
    this.createPasswordAccount = false,
    required this.checkUsername,
    required this.register,
  });

  @override
  State<RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<RegistrationDialog> {
  final _form = GlobalKey<FormState>();
  late final _fullName = TextEditingController(text: widget.initialFullName);
  late final _username = TextEditingController(text: widget.loginUsername);
  final _gmail = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _cv = TextEditingController();
  String? _gender;
  bool _publicAssistant = false;
  bool _busy = false;
  bool _checkingUsername = false;
  bool _available = false;
  String? _usernameMessage;
  String? _submitMessage;
  List<String> _suggestions = [];
  int _usernameCheck = 0;

  /// The username the server last answered for; editing it clears this, so
  /// an unchanged name is never sent again.
  String? _checkedUsername;

  /// A request still on its way, shared by a focus change and a tap on save
  /// that ask about the same name at the same moment.
  ({String username, Future<bool> answer})? _pendingCheck;

  @override
  void dispose() {
    for (final controller in [
      _fullName,
      _username,
      _gmail,
      _password,
      _confirmation,
      _cv,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validateUsername(String? value) {
    final username = value?.trim() ?? '';
    if (username.isEmpty) return 'أدخل اسم المستخدم.';
    if (username.contains(' ')) return 'اسم المستخدم يجب ألا يحتوي على مسافات.';
    // A finished sign-in name cannot be edited here, so it is not re-judged.
    if (widget.loginUsername == null && !isPasswordUsername(username)) {
      return usernameRuleMessage;
    }
    return null;
  }

  String _takenMessage(String username) => 'اسم المستخدم "$username" غير متاح';

  void _clearUsernameStatus() {
    _usernameCheck++;
    _checkedUsername = null;
    _pendingCheck = null;
    setState(() {
      _usernameMessage = null;
      _available = false;
      _checkingUsername = false;
      _suggestions = [];
    });
  }

  /// Whether the username is free, asking the server only when it has not
  /// already answered for this exact name.
  Future<bool> _checkAvailability() async {
    final username = normalizeUsername(_username.text);
    if (_checkedUsername == username) return _available;
    final pending = _pendingCheck;
    if (pending != null && pending.username == username) return pending.answer;
    final answer = _askServer(username);
    _pendingCheck = (username: username, answer: answer);
    try {
      return await answer;
    } finally {
      if (identical(_pendingCheck?.answer, answer)) _pendingCheck = null;
    }
  }

  Future<bool> _askServer(String username) async {
    final check = ++_usernameCheck;
    setState(() => _checkingUsername = true);
    try {
      final result = await widget.checkUsername(
        username,
        widget.loginUsername == null,
      ).timeout(_serverDeadline);
      if (!mounted || check != _usernameCheck) return false;
      _checkedUsername = username;
      setState(() {
        _available = result.available;
        _usernameMessage = result.available ? null : _takenMessage(username);
        _suggestions = result.available ? [] : result.suggestions;
      });
      return result.available;
    } catch (error) {
      if (mounted && check == _usernameCheck) {
        setState(
          () => _usernameMessage = error is TimeoutException
              ? _connectionStalled
              : 'تعذر التحقق من اسم المستخدم. حاول مرة أخرى.',
        );
      }
      return false;
    } finally {
      if (mounted && check == _usernameCheck) {
        setState(() => _checkingUsername = false);
      }
    }
  }

  /// The form fields currently showing an error, top to bottom.
  List<(Element, String)> _fieldErrors() {
    final errors = <(Element, String)>[];
    void visit(Element element) {
      if (element is StatefulElement && element.state is FormFieldState) {
        final field = element.state as FormFieldState;
        if (field.hasError) {
          errors.add((element, field.errorText ?? _fixFields));
          return;
        }
      }
      element.visitChildren(visit);
    }

    _form.currentContext?.visitChildElements(visit);
    return errors;
  }

  /// Every warning in this form opens a popup, so it cannot hide below the
  /// visible part of the dialog on a small phone or tablet screen.
  Future<void> _showWarning(List<String> lines) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('تنبيه'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(lines.length > 1 ? '• $line' : line),
            ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('حسنًا'),
        ),
      ],
    ),
  );

  /// Shows the field errors in a popup, then scrolls to the first one.
  Future<void> _warnAboutFields() async {
    final errors = _fieldErrors();
    if (errors.isEmpty) return;
    await _showWarning([for (final (_, text) in errors) text]);
    if (!mounted) return;
    final remaining = _fieldErrors();
    if (remaining.isEmpty) return;
    await Scrollable.ensureVisible(
      remaining.first.$1,
      duration: const Duration(milliseconds: 300),
      alignment: 0.2,
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_form.currentState!.validate()) {
      setState(() => _submitMessage = null);
      await _warnAboutFields();
      return;
    }
    setState(() {
      _busy = true;
      _submitMessage = null;
    });
    String? failure;
    var usernameTaken = false;
    try {
      final available = await _checkAvailability();
      if (!mounted) return;
      if (!available) {
        usernameTaken = true;
      } else {
        await widget.register((
          fullName: _fullName.text.trim(),
          username: normalizeUsername(_username.text),
          gender: _gender!,
          isPublicAssistant: _publicAssistant,
          quranicCv: _publicAssistant ? _cv.text.trim() : '',
          password: widget.createPasswordAccount ? _password.text : null,
          gmail: _gmail.text.trim(),
        )).timeout(_serverDeadline);
        if (mounted) Navigator.of(context).pop();
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        setState(() {
          _available = false;
          if (error.code == 'already-exists') {
            _usernameMessage = _takenMessage(normalizeUsername(_username.text));
            usernameTaken = true;
          } else {
            failure = _submitMessage = _tryAgain;
          }
        });
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(() {
          failure = _submitMessage = switch (error.code) {
            'email-already-in-use' =>
              _gmail.text.trim().isEmpty ? _usernameInUse : _gmailInUse,
            'invalid-email' =>
              'تعذّر استخدام اسم المستخدم أو الجيميل. راجعهما ثم أعد المحاولة.',
            'weak-password' =>
              'كلمة السر لا تستوفي شروط الأمان. جرّب كلمة سر أقوى.',
            _ => _tryAgain,
          };
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => failure = _submitMessage = error is TimeoutException
              ? _connectionStalled
              : _tryAgain,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (usernameTaken) {
      await _showWarning([
        _usernameMessage ?? _takenMessage(normalizeUsername(_username.text)),
        if (_suggestions.isNotEmpty) 'أسماء متاحة: ${_suggestions.join('، ')}',
      ]);
    } else if (failure != null) {
      await _showWarning([failure!]);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        widget.createPasswordAccount
            ? passwordSignupLabel
            : 'إكمال البيانات التعريفية',
      ),
      scrollable: true,
      content: SizedBox(
        width: 450,
        child: Form(
          key: _form,
          child: Column(
            spacing: 10,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'يرجى اختيار اسم مستخدم فريد ليتمكن المساعدون من العثور عليك',
              ),
              TextFormField(
                key: const Key('registration-full-name'),
                controller: _fullName,
                enabled: !_busy,
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'أدخل الاسم الكامل.'
                    : null,
                decoration: const InputDecoration(labelText: 'الاسم الكامل'),
              ),
              Focus(
                onFocusChange: (hasFocus) {
                  if (!hasFocus &&
                      !_busy &&
                      _validateUsername(_username.text) == null) {
                    _checkAvailability();
                  }
                },
                child: TextFormField(
                  key: const Key('registration-username'),
                  controller: _username,
                  readOnly: widget.loginUsername != null,
                  enabled: !_busy,
                  autocorrect: false,
                  validator: _validateUsername,
                  onChanged: (_) => _clearUsernameStatus(),
                  decoration: InputDecoration(
                    labelText: _usernameLabel,
                    errorText: _usernameMessage,
                    suffixIcon: _checkingUsername
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : _available
                        ? Icon(Icons.check, color: AppPalette.of(context).success)
                        : null,
                  ),
                ),
              ),
              if (_suggestions.isNotEmpty)
                Wrap(
                  spacing: 4,
                  children: [
                    for (final suggestion in _suggestions)
                      ActionChip(
                        label: Text(suggestion),
                        onPressed: _busy
                            ? null
                            : () {
                                _username.text = suggestion;
                                _clearUsernameStatus();
                              },
                      ),
                  ],
                ),
              if (widget.createPasswordAccount) ...[
                _PasswordField(
                  key: const Key('registration-password'),
                  controller: _password,
                  enabled: !_busy,
                  isNew: true,
                  validator: (value) => (value?.runes.length ?? 0) < 8
                      ? 'كلمة السر يجب أن تتكون من 8 أحرف على الأقل.'
                      : null,
                ),
                _PasswordField(
                  key: const Key('registration-confirmation'),
                  controller: _confirmation,
                  label: 'تأكيد كلمة السر',
                  enabled: !_busy,
                  isNew: true,
                  validator: (value) => value != _password.text
                      ? 'كلمتا السر غير متطابقتين.'
                      : null,
                ),
                TextFormField(
                  key: const Key('registration-gmail'),
                  controller: _gmail,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  validator: (value) =>
                      value!.trim().isEmpty || isGmailAddress(value)
                      ? null
                      : 'أدخل عنوان جيميل ينتهي بـ gmail.com.',
                  decoration: const InputDecoration(labelText: _gmailLabel),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(_recoveryNotice),
                ),
              ],
              const SizedBox(height: 12),
              FormField<String>(
                validator: (_) => _gender == null ? 'يرجى اختيار الجنس' : null,
                builder: (field) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('الجنس'),
                    RadioGroup<String>(
                      groupValue: _gender,
                      onChanged: (value) {
                        setState(() => _gender = value);
                        field.didChange(value);
                      },
                      child: Wrap(
                        children: [
                          for (final gender in const ['ذكر', 'أنثى'])
                            SizedBox(
                              width: 120,
                              child: RadioListTile<String>(
                                enabled: !_busy,
                                contentPadding: EdgeInsets.zero,
                                title: Text(gender),
                                value: gender,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (field.hasError) _FormMessage(field.errorText!),
                  ],
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'مستعد لتلقي طلبات المساعدة في التسميع من غير أصدقائي على التطبيق',
                ),
                subtitle: const Text('اختياري'),
                value: _publicAssistant,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _publicAssistant = value!),
              ),
              if (_publicAssistant)
                TextFormField(
                  controller: _cv,
                  enabled: !_busy,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'السيرة القرآنية',
                    hintText: 'اذكر عدد الأجزاء، إجادتك للتجويد، الإجازات...',
                  ),
                  validator: (value) {
                    final length = value!.trim().length;
                    return length < 30 || length > 500
                        ? 'السيرة القرآنية يجب أن تكون بين 30 و 500 حرف (الحالي: $length)'
                        : null;
                  },
                ),
              if (_submitMessage != null) _FormMessage(_submitMessage!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text(_cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('حفظ والدخول'),
        ),
      ],
    ),
  );
}

class _PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool isNew;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onSubmitted;

  const _PasswordField({
    super.key,
    required this.controller,
    this.label = _passwordLabel,
    required this.enabled,
    this.isNew = false,
    this.validator,
    this.onSubmitted,
  });

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    validator: widget.validator,
    onFieldSubmitted: widget.onSubmitted,
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: _hidden ? 'إظهار كلمة السر' : 'إخفاء كلمة السر',
        onPressed: widget.enabled
            ? () => setState(() => _hidden = !_hidden)
            : null,
        icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
      ),
    ),
  );
}

class _FormMessage extends StatelessWidget {
  final String message;

  const _FormMessage(this.message);

  @override
  Widget build(BuildContext context) =>
      Semantics(liveRegion: true, child: Text(message));
}
