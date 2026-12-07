import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import 'people_provider.dart';

/// Phase 21 on-device People & Faces catalogue sheet.
class PeopleSheet extends ConsumerStatefulWidget {
  const PeopleSheet({super.key, this.onSelectPerson});

  final ValueChanged<PersonRecord>? onSelectPerson;

  @override
  ConsumerState<PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends ConsumerState<PeopleSheet> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(peopleProvider);
    final notifier = ref.read(peopleProvider.notifier);
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Insets.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.face_retouching_natural_outlined),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    'People & Faces',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (state.optInEnabled)
                  TextButton(
                    key: const Key('people-clear-index'),
                    onPressed: notifier.clearIndex,
                    child: const Text('Clear index'),
                  ),
              ],
            ),
            const SizedBox(height: Insets.xs),
            SwitchListTile(
              key: const Key('people-opt-in-toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('On-device People Index (Opt-in)'),
              subtitle: const Text(
                'Face embeddings are local only and never leave your device.',
              ),
              value: state.optInEnabled,
              onChanged: notifier.setOptIn,
            ),
            if (state.optInEnabled) ...[
              const SizedBox(height: Insets.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('people-name-input'),
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Add or name person',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  FilledButton(
                    key: const Key('people-add-button'),
                    onPressed: state.loading
                        ? null
                        : () async {
                            final name = _nameController.text;
                            _nameController.clear();
                            await notifier.createPerson(name);
                          },
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: Insets.sm),
              if (state.loading)
                const Padding(
                  padding: EdgeInsets.all(Insets.sm),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (state.people.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Insets.md),
                  child: Text(
                    'No people indexed yet.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: state.people.length,
                    itemBuilder: (context, index) {
                      final person = state.people[index];
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            person.name.isEmpty
                                ? '?'
                                : person.name[0].toUpperCase(),
                          ),
                        ),
                        title: Text(person.name),
                        subtitle: Text('${person.memberCount} photos'),
                        onTap: widget.onSelectPerson == null
                            ? null
                            : () {
                                widget.onSelectPerson!(person);
                                Navigator.of(context).maybePop();
                              },
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
