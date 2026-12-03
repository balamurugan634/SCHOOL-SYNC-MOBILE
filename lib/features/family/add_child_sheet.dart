import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../data/models/family.dart';
import 'family_messages.dart';
import 'family_providers.dart';

/// "Add another child": the other child's username and password (proof that the family holds that login). Pops with the child that was
/// added, or null when the sheet is closed without adding.
///
/// A wrong username and a wrong password look the same (see `describeFamilyFailure`): the sheet never says whether a username exists.
Future<FamilyMember?> showAddChildSheet(BuildContext context) => showAppSheet<FamilyMember>(context, builder: (_) => const AddChildSheet());

class AddChildSheet extends ConsumerStatefulWidget {
  const AddChildSheet({super.key});

  @override
  ConsumerState<AddChildSheet> createState() => _AddChildSheetState();
}

class _AddChildSheetState extends ConsumerState<AddChildSheet> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _obscure = true;
  bool _saving = false;
  FamilyFailure? _failure;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _failure = null;
    });
    final before = ref.read(familyProvider).value?.members.map((m) => m.userId).toSet() ?? const <String>{};
    try {
      final family = await ref.read(familyProvider.notifier).link(username: _username.text, password: _password.text);
      if (!mounted) return;
      final added = family.members.where((m) => !before.contains(m.userId)).firstOrNull ?? family.others.firstOrNull;
      Navigator.of(context).pop(added);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failure = describeFamilyFailure(e);
        _saving = false;
        _password.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SheetFrame(
        title: 'Add another child',
        subtitle: 'Enter the username and password of their student login.',
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _username,
                enabled: !_saving,
                autofocus: true,
                // No autofill: the phone would offer the login that is already signed in.
                autofillHints: const <String>[],
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                decoration: const InputDecoration(labelText: 'Child\'s username', prefixIcon: Icon(Icons.person_outline_rounded)),
                validator: (v) => (v == null || v.trim().length < 2) ? 'Enter the child\'s username' : null,
              ),
              const SizedBox(height: Gaps.md),
              TextFormField(
                controller: _password,
                focusNode: _passwordFocus,
                enabled: !_saving,
                obscureText: _obscure,
                autofillHints: const <String>[],
                enableSuggestions: false,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Child\'s password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(tooltip: _obscure ? 'Show password' : 'Hide password', icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _obscure = !_obscure)),
                ),
                validator: (v) => (v == null || v.isEmpty) ? 'Enter the child\'s password' : null,
              ),
              if (_failure != null) ...[const SizedBox(height: Gaps.md), InfoBanner(tone: BannerTone.danger, title: _failure!.title, message: _failure!.message)],
              const SizedBox(height: Gaps.md),
              Text('Both children keep their own login. This only lets you switch between them on this phone.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
              const SizedBox(height: Gaps.lg),
              PrimaryButton(label: 'Add child', loading: _saving, onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
