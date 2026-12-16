import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/local_store_service.dart';
import '../../services/room_service.dart';
import 'app_toast.dart';
import 'liquid_glass.dart';

class ProfileNameModal extends StatefulWidget {
  final bool isFirstBoot;
  final bool embeddedInSheet;

  const ProfileNameModal({
    super.key,
    this.isFirstBoot = false,
    this.embeddedInSheet = false,
  });

  static Future<void> show(BuildContext context, {bool isFirstBoot = false}) {
    return showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: !isFirstBoot,
      enableDrag: !isFirstBoot,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      builder: (_) => ProfileNameModal(
        isFirstBoot: isFirstBoot,
        embeddedInSheet: true,
      ),
    );
  }

  @override
  State<ProfileNameModal> createState() => _ProfileNameModalState();
}

class _ProfileNameModalState extends State<ProfileNameModal> {
  late final TextEditingController _nameController;
  final List<Color> _avatarColors = [
    AppColors.accent,
    AppColors.accentBright,
    Colors.amberAccent,
    Colors.tealAccent,
    AppColors.accentDim,
    Colors.pinkAccent,
  ];

  @override
  void initState() {
    super.initState();
    final localStore = Provider.of<LocalStoreService>(context, listen: false);
    _nameController = TextEditingController(text: localStore.username);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _saveProfile() {
    final newName = _nameController.text.trim();
    if (newName.isEmpty) {
      AppToast.show(context, 'Name cannot be empty', type: ToastType.warning);
      return;
    }

    final localStore = Provider.of<LocalStoreService>(context, listen: false);
    final roomService = Provider.of<RoomService>(context, listen: false);

    localStore.updateUsername(newName);
    if (roomService.isInParty) {
      roomService.renameUser(newName);
    }

    Navigator.of(context).pop();
    AppToast.show(
      context,
      'Display name updated to "$newName"',
      type: ToastType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = widget.embeddedInSheet ? 0.0 : MediaQuery.of(context).viewInsets.bottom;
    final localStore = Provider.of<LocalStoreService>(context);
    final palette = AppColors.of(context);
    final innerFill = (palette.isDark ? Colors.black : Colors.white).withValues(alpha: 0.25);

    final Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.embeddedInSheet) ...[
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: palette.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.person_rounded, color: AppColors.accentBright, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isFirstBoot ? 'Welcome to JakiFlix' : 'Your Profile',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    widget.isFirstBoot
                        ? 'Choose your preferred name for watch parties & chat'
                        : 'Sovereign Identity • No Account Required',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Center(
          child: Column(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: _avatarColors[localStore.avatarIndex % _avatarColors.length],
                child: Text(
                  _nameController.text.isNotEmpty
                      ? _nameController.text[0].toUpperCase()
                      : 'U',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_avatarColors.length, (index) {
                  final isSelected = localStore.avatarIndex == index;
                  return GestureDetector(
                    onTap: () => localStore.updateAvatarIndex(index),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: _avatarColors[index],
                        shape: BoxShape.circle,
                        border: isSelected
                            ? Border.all(color: palette.textPrimary, width: 2.5)
                            : null,
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'DISPLAY NAME',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _nameController,
          style: TextStyle(color: palette.textPrimary, fontSize: 15),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Enter your name (e.g. Ejhay, Alex)',
            hintStyle: TextStyle(color: palette.textMuted),
            filled: true,
            fillColor: innerFill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: palette.glassBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.accentBright, width: 1.5),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: innerFill,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.glassBorder),
          ),
          child: Row(
            children: [
              const Icon(Icons.shield_outlined, color: Colors.greenAccent, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Device ID: ${localStore.peerId} (${localStore.deviceType})',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _saveProfile,
            child: Text(
              widget.isFirstBoot ? 'Get Started' : 'Save Display Name',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ),
        ),
      ],
    );

    if (widget.embeddedInSheet) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(child: body),
      );
    }

    return LiquidGlassCard(
      borderRadius: 24,
      blurBackdrop: true,
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: body,
    );
  }
}
