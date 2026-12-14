import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../brand/cat_brain.dart' show CatToy;
import '../brand/kuro_cat.dart';
import '../brand/kuro_logo.dart';
import '../glass/glass_kit.dart';
import 'legal_sheet.dart';

/// Who made KURO.
const String kuroCreator = 'rvn_lrc';

/// Opens the About sheet: a black cat on a ledge, the logo, the version and the
/// credit, each easing in one after the other.
Future<void> showAboutSheet(BuildContext context, {required String version}) {
  return showGlassSheet<void>(
    context,
    builder: (_) => AboutSheetBody(version: version),
  );
}

/// The body of the About sheet. The cat looks at the finger anywhere on it
/// and goes after it; a row of toys under the ledge changes what the finger
/// is (a laser dot, a feather, a toy mouse) and brings out the yarn, a box
/// and a treat.
class AboutSheetBody extends StatefulWidget {
  const AboutSheetBody({super.key, required this.version});

  final String version;

  @override
  State<AboutSheetBody> createState() => _AboutSheetBodyState();
}

class _AboutSheetBodyState extends State<AboutSheetBody>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<Offset?> _pointer = ValueNotifier<Offset?>(null);
  final GlobalKey<KuroCatState> _cat = GlobalKey<KuroCatState>();
  final GlobalKey _toys = GlobalKey();
  final GlobalKey _legalButton = GlobalKey();

  /// What the finger is.
  CatToy _toy = CatToy.laser;

  /// A touch that began on the toy row or legal button is a button press, not a toy.
  bool _onControls = false;

  static bool _containsPosition(GlobalKey key, Offset globalPosition) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox &&
        box.hasSize &&
        (box.localToGlobal(Offset.zero) & box.size).contains(globalPosition);
  }

  void _down(PointerEvent e) {
    _onControls =
        _containsPosition(_toys, e.position) ||
        _containsPosition(_legalButton, e.position);
    if (!_onControls) _pointer.value = e.position;
  }

  void _move(PointerEvent e) {
    if (!_onControls) _pointer.value = e.position;
  }

  void _up(PointerEvent e) {
    _onControls = false;
    _pointer.value = null;
  }

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _intro.value = 1;
    } else if (_intro.status == AnimationStatus.dismissed) {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _pointer.dispose();
    _intro.dispose();
    super.dispose();
  }

  /// A step of the entrance: fades and rises over the given part of the whole.
  Widget _step(double from, double to, Widget child) {
    final curve = CurvedAnimation(
      parent: _intro,
      curve: Interval(from, to, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: curve,
      builder: (context, child) => Opacity(
        opacity: curve.value,
        child: Transform.translate(
          offset: Offset(0, (1 - curve.value) * 12),
          child: child,
        ),
      ),
      child: child,
    );
  }

  /// The toys: three for the finger (one chosen at a time), then the yarn,
  /// the box and a treat (tap it, or drag it onto the floor).
  Widget _toyRow() {
    // Screen readers hear which of the three is chosen.
    Widget mode(CatToy toy, IconData icon, String label) => Semantics(
      selected: _toy == toy,
      child: GlassIconButton(
        icon: icon,
        label: label,
        iconSize: 20,
        selected: _toy == toy,
        onTap: () => setState(() => _toy = toy),
      ),
    );
    final treat = GlassIconButton(
      icon: Icons.set_meal_outlined,
      label: 'Give a treat',
      iconSize: 20,
      onTap: () => _cat.currentState?.giveTreat(),
    );
    return Wrap(
      key: _toys,
      alignment: WrapAlignment.center,
      spacing: 2,
      runSpacing: 2,
      children: [
        mode(CatToy.laser, Icons.radio_button_checked_rounded, 'Laser dot'),
        mode(CatToy.feather, Icons.air_rounded, 'Feather'),
        mode(CatToy.mouse, Icons.mouse_outlined, 'Toy mouse'),
        GlassIconButton(
          icon: Icons.sports_baseball_outlined,
          label: 'Roll the yarn',
          iconSize: 20,
          onTap: () => _cat.currentState?.rollYarn(),
        ),
        GlassIconButton(
          icon: Icons.inventory_2_outlined,
          label: 'Box',
          iconSize: 20,
          onTap: () => _cat.currentState?.toggleBox(),
        ),
        Draggable<CatTreat>(
          data: const CatTreat(),
          feedback: Icon(
            Icons.set_meal_rounded,
            size: 44,
            color: context.kuro.ink,
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: treat),
          child: treat,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _step(
                0.0,
                0.4,
                KuroCat(
                  key: _cat,
                  pointer: _pointer,
                  toy: _toy,
                  listening: context.select<PlayerProvider, bool>(
                    (p) => p.isPlaying,
                  ),
                  songId: context.select<PlayerProvider, String?>(
                    (p) => p.currentSong?.id,
                  ),
                ),
              ),
              // The ledge the cat sits on.
              Container(
                height: 2.5,
                decoration: BoxDecoration(
                  color: kuro.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 10),
              _step(0.15, 0.5, _toyRow()),
              const SizedBox(height: 18),
              _step(0.2, 0.6, const KuroLogo(height: 32)),
              const SizedBox(height: 10),
              _step(
                0.3,
                0.7,
                Text(
                  widget.version,
                  style: TextStyle(color: kuro.inkMuted, fontSize: 13),
                ),
              ),
              const SizedBox(height: 18),
              _step(
                0.5,
                1.0,
                Text.rich(
                  TextSpan(
                    style: TextStyle(color: kuro.inkSecondary, fontSize: 16),
                    children: [
                      const TextSpan(text: 'Created by '),
                      TextSpan(
                        text: kuroCreator,
                        style: TextStyle(
                          color: kuro.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              _step(
                0.6,
                1.0,
                FlatTextButton(
                  key: _legalButton,
                  label: 'Legal & licences',
                  fontSize: 13,
                  bold: false,
                  color: kuro.inkMuted,
                  onTap: () => showLegalSheet(context, version: widget.version),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
