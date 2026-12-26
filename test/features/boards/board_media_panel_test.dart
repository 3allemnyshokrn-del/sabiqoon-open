import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Board back navigation', () {
    for (final session in [false, true]) {
      for (final ending in [false, true]) {
        test('panel wins for session=$session, ending=$ending', () {
          expect(
            boardBackAction(
              panelOpen: true,
              sessionMode: session,
              endingSession: ending,
            ),
            BoardBackAction.closePanel,
          );
        });
      }
    }

    test('free reading never asks to leave a session', () {
      expect(
        boardBackAction(
          panelOpen: false,
          sessionMode: false,
          endingSession: false,
        ),
        BoardBackAction.allow,
      );
    });

    test('after panel close only an active session asks for confirmation', () {
      for (final ending in [false, true]) {
        expect(
          boardBackAction(
            panelOpen: false,
            sessionMode: true,
            endingSession: ending,
          ),
          ending ? BoardBackAction.allow : BoardBackAction.confirmSession,
        );
      }
    });
  });

  group('Tadabbur frame after the controls are laid out', () {
    test('keeps the portrait ratio when height permits', () {
      expect(tadabburVideoHeight(324, 650), 576);
    });

    test('never forces a minimum height over the controls', () {
      expect(tadabburVideoHeight(326, 348), 348);
      expect(tadabburVideoHeight(378, 120), 120);
      expect(tadabburVideoHeight(356, 0), 0);
    });
  });

  group('Tadabbur video end', () {
    bool ended(
      double previous,
      double position,
      double duration, {
      bool laterQuestion = false,
      double speed = 1,
    }) => tadabburVideoReachedEnd(
      position: position,
      previousPosition: previous,
      duration: duration,
      speed: speed,
      hasLaterTimedQuestion: laterQuestion,
    );

    test('is reached just before the video can replay itself', () {
      expect(ended(176.3, 176.4, 177), false);
      expect(ended(176.4, 176.5, 177), true);
    });

    test('is found after a missed check when the video replayed', () {
      expect(ended(29.4, 0.1, 30), true);
      expect(ended(20, 0.1, 30), false);
      expect(ended(-1, 0.1, 30), false);
    });

    test('does not mistake the start of a very short video for a replay', () {
      expect(ended(1.2, 1.3, 4), false);
    });

    test('waits for a timed question in the last half second', () {
      expect(ended(29.8, 29.9, 30.4, laterQuestion: true), false);
      expect(ended(29.8, 29.9, 30.4), true);
    });

    test('allows for the larger steps of a faster video', () {
      expect(ended(175.7, 176.1, 177), false);
      expect(ended(175.7, 176.1, 177, speed: 2), true);
      expect(ended(27.4, 1.9, 30, speed: 2), true);
      expect(ended(176.2, 176.4, 177, speed: 0.5), false);
    });

    test('is never reached while the duration is unknown', () {
      expect(ended(29, 30, 0), false);
    });
  });
}
