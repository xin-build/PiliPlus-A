import 'package:PiliPlus/pages/main/view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shouldUseBottomNavigationBar', () {
    test('defaults to sidebar on desktop and bottom bar on mobile', () {
      expect(defaultUseSideBar(isDesktop: true), isTrue);
      expect(defaultUseSideBar(isDesktop: false), isFalse);
      expect(
        shouldUseBottomNavigationBar(
          useSideBar: defaultUseSideBar(isDesktop: true),
          isDesktop: true,
          isPortrait: false,
        ),
        isFalse,
      );
    });

    test('allows PC bottom navigation when sidebar is explicitly disabled', () {
      expect(
        shouldUseBottomNavigationBar(
          useSideBar: false,
          isDesktop: true,
          isPortrait: false,
        ),
        isTrue,
      );
    });

    test('keeps portrait bottom navigation on mobile', () {
      expect(
        shouldUseBottomNavigationBar(
          useSideBar: false,
          isDesktop: false,
          isPortrait: true,
        ),
        isTrue,
      );
    });

    test('uses the sidebar only when explicitly requested', () {
      expect(
        shouldUseBottomNavigationBar(
          useSideBar: true,
          isDesktop: true,
          isPortrait: false,
        ),
        isFalse,
      );
      expect(
        shouldUseBottomNavigationBar(
          useSideBar: true,
          isDesktop: false,
          isPortrait: true,
        ),
        isFalse,
      );
    });

    test('uses the sidebar for non-desktop landscape layouts', () {
      expect(
        shouldUseBottomNavigationBar(
          useSideBar: false,
          isDesktop: false,
          isPortrait: false,
        ),
        isFalse,
      );
    });
  });
}
