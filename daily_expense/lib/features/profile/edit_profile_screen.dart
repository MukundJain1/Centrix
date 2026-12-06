import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../../core/widgets/ios_kit.dart';
import '../../core/widgets/themed_date_picker.dart';
import '../auth/data/auth_models.dart';
import '../auth/data/auth_repository.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _occupationController = TextEditingController();
  final ScrollController _scroll = ScrollController();

  DateTime? _dob;
  String? _selectedGender;
  String? _ageError;
  bool _loading = false;
  bool _saving = false;

  static const _genders = [
    'Male',
    'Female',
    'Non-binary',
    'Prefer not to say',
  ];

  static const _occupations = [
    'Student',
    'Salaried',
    'Freelancer',
    'Business',
    'Homemaker',
  ];

  @override
  void initState() {
    super.initState();
    final cached = AuthRepository.instance.currentUser.value;
    if (cached != null) {
      _applyUser(cached);
    } else {
      _fetchProfile();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _nameController.dispose();
    _ageController.dispose();
    _occupationController.dispose();
    super.dispose();
  }

  // =========================================================================
  //  LOGIC (unchanged behaviour)
  // =========================================================================

  void _applyUser(MeModel user) {
    _nameController.text = user.fullName ?? '';
    _ageController.text = user.age != null ? '${user.age}' : '';
    _dob = user.dateOfBirth;
    _selectedGender = user.gender;
    _occupationController.text = user.occupation ?? '';
  }

  Future<void> _fetchProfile() async {
    setState(() => _loading = true);
    try {
      final user = await AuthRepository.instance.me();
      if (!mounted) return;
      setState(() {
        _applyUser(user);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppSnackbar.error(context, 'Could not load profile details.');
    }
  }

  String? _validateAge(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > 3) return 'Please enter a valid age';
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed < 1 || parsed > 999) {
      return 'Please enter a valid age';
    }
    return null;
  }

  void _onAgeChanged(String value) {
    setState(() => _ageError = _validateAge(value));
  }

  void _onDobChanged(DateTime? picked) {
    setState(() {
      _dob = picked;
      if (picked != null && _ageController.text.trim().isEmpty) {
        final now = DateTime.now();
        int years = now.year - picked.year;
        if (now.month < picked.month ||
            (now.month == picked.month && now.day < picked.day)) {
          years--;
        }
        if (years >= 1 && years <= 999) {
          _ageController.text = '$years';
          _ageError = null;
        }
      }
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();

    final ageValidation = _validateAge(_ageController.text);
    if (ageValidation != null) {
      HapticFeedback.heavyImpact();
      setState(() => _ageError = ageValidation);
      return;
    }

    setState(() => _saving = true);
    final rawAge = _ageController.text.trim();
    final parsedAge = rawAge.isEmpty ? null : int.parse(rawAge);

    try {
      await AuthRepository.instance.updateProfile(
        fullName: _nameController.text.trim(),
        age: parsedAge,
        dateOfBirth: _dob,
        gender: _selectedGender,
        occupation: _occupationController.text.trim(),
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not save profile. Please try again.');
    }
  }

  // =========================================================================
  //  UI
  // =========================================================================

  String get _initials {
    final parts = _nameController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return AuthRepository.instance.currentUser.value?.initials ?? 'U';
    }
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  Widget _avatarCard() {
    final name = _nameController.text.trim();
    final occ = _occupationController.text.trim();

    return PastelCard(
      colors: AppColors.mintCardGradient,
      radius: 28,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.textOnPastel.withValues(alpha: 0.10),
              border: Border.all(
                color: AppColors.textOnPastel.withValues(alpha: 0.18),
                width: 1.6,
              ),
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Text(
                _initials,
                key: ValueKey(_initials),
                style: AppText.displayFont(
                  fontSize: 26,
                  color: AppColors.textOnPastel,
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Your name' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.displayFont(
                    fontSize: 22,
                    letterSpacing: -0.6,
                    color: name.isEmpty
                        ? AppColors.textOnPastel.withValues(alpha: 0.5)
                        : AppColors.textOnPastel,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (occ.isNotEmpty) occ,
                    if (_ageController.text.trim().isNotEmpty)
                      '${_ageController.text.trim()} yrs',
                  ].join(' · ').isEmpty
                      ? 'Personalize your account'
                      : [
                          if (occ.isNotEmpty) occ,
                          if (_ageController.text.trim().isNotEmpty)
                            '${_ageController.text.trim()} yrs',
                        ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textOnPastel.withValues(alpha: 0.72),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            text.toUpperCase(),
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    int? maxLength,
    ValueChanged<String>? onChanged,
    bool hasError = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: capitalization,
      inputFormatters: inputFormatters,
      maxLength: maxLength,
      onChanged: onChanged ?? (_) => setState(() {}),
      cursorColor: AppColors.secondaryAccent,
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
      ),
      decoration: iosInputDecoration(
        hint: hint,
        error: hasError,
        hideCounter: true,
        prefixIcon: Icon(
          icon,
          size: 20,
          color: hasError ? AppColors.danger : AppColors.primaryAccent,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'Edit Profile',
      subtitle: 'Personalize your account details. All fields are optional.',
      controller: _scroll,
      loading: _loading,
      onBack: () => Navigator.of(context).maybePop(),
      bottom: FrostedBottomBar(
        child: PrimaryActionButton(
          label: 'Save Profile',
          loading: _saving,
          color: AppColors.secondaryAccent,
          onTap: _ageError != null ? null : _save,
        ),
      ),
      children: [
        _avatarCard(),
        FloatingCard(
          tint: AppColors.primaryAccent,
          phase: 0.0,
          scrollController: _scroll,
          margin: const EdgeInsets.only(bottom: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Full name', Icons.person_outline_rounded,
                  AppColors.primaryAccent),
              _field(
                controller: _nameController,
                hint: 'Enter your name',
                icon: Icons.badge_outlined,
                capitalization: TextCapitalization.words,
                maxLength: 80,
              ),
              const SizedBox(height: 20),
              _label('Age', Icons.tag_rounded, AppColors.primaryAccent),
              _field(
                controller: _ageController,
                hint: 'Enter your age',
                icon: Icons.cake_outlined,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _onAgeChanged,
                hasError: _ageError != null,
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _ageError == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 8, left: 4),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.danger,
                              size: 15,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _ageError!,
                              style: const TextStyle(
                                color: AppColors.danger,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 20),
              _label('Date of birth', Icons.event_outlined,
                  AppColors.primaryAccent),
              ThemedDatePickerField(
                value: _dob,
                onChanged: _onDobChanged,
                firstDate: DateTime(1920, 1, 1),
                lastDate: DateTime.now(),
              ),
            ],
          ),
        ),
        FloatingCard(
          tint: AppColors.tertiaryAccent,
          phase: 0.4,
          scrollController: _scroll,
          margin: const EdgeInsets.only(bottom: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Gender', Icons.wc_rounded, AppColors.tertiaryAccent),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in _genders)
                    SoftChip(
                      label: g,
                      selected: _selectedGender == g,
                      color: AppColors.tertiaryAccent,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(
                          () => _selectedGender =
                              _selectedGender == g ? null : g,
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        FloatingCard(
          tint: AppColors.secondaryAccent,
          phase: 0.75,
          scrollController: _scroll,
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Occupation', Icons.work_outline_rounded,
                  AppColors.secondaryAccent),
              _field(
                controller: _occupationController,
                hint: 'e.g. Software Engineer, Student',
                icon: Icons.work_outline_rounded,
                capitalization: TextCapitalization.words,
                maxLength: 60,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final occ in _occupations)
                    SoftChip(
                      label: occ,
                      color: AppColors.secondaryAccent,
                      selected: _occupationController.text
                              .trim()
                              .toLowerCase() ==
                          occ.toLowerCase(),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _occupationController.text = occ);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}