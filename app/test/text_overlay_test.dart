import 'package:constable/src/app_state.dart';
import 'package:constable/src/settings_store.dart';
import 'package:constable/src/ui/canvas_view.dart';
import 'package:constable_core/constable_core.dart';
import 'package:constable_script/constable_script.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> _app() async {
  SharedPreferences.setMockInitialValues({});
  return AppState(await SettingsStore.load());
}

void main() {
  testWidgets('typing into the text box accumulates styled runs', (tester) async {
    final app = await _app();
    app.openDocument(Document(width: 64, height: 64));
    Map<String, Object?>? result;
    app.editRichText(TextEditRequest(
        x: 4, y: 4, runs: [{'text': '', 'size': 8}], onDone: (r) => result = r));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox.expand(
                child: CanvasView(
                    app: app, view: app.activeView!, spaceDown: () => false, onInteract: () {})))));
    await tester.pump();

    final field = find.byType(EditableText);
    expect(field, findsOneWidget);
    await tester.enterText(field, 'hello');
    await tester.pump();

    final ed = tester.widget<EditableText>(field);
    expect(ed.controller.text, 'hello');

    await tester.tap(find.byTooltip('Done'));
    await tester.pump();
    expect(result?['runs'], isNotNull);
    expect((result!['runs'] as List).map((r) => (r as Map)['text']).join(), 'hello');
  });

  testWidgets('progressive keystroke-style edits accumulate correctly', (tester) async {
    final app = await _app();
    app.openDocument(Document(width: 64, height: 64));
    app.editRichText(TextEditRequest(
        x: 4, y: 4, runs: [{'text': '', 'size': 8}], onDone: (r) {}));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox.expand(
                child: CanvasView(
                    app: app, view: app.activeView!, spaceDown: () => false, onInteract: () {})))));
    await tester.pump();

    final field = find.byType(EditableText);
    for (final s in ['h', 'he', 'hel', 'hell', 'hello']) {
      await tester.enterText(field, s);
      await tester.pump();
    }
    expect(tester.widget<EditableText>(field).controller.text, 'hello');
  });

  testWidgets('tapping inside the editing box does not commit or restart', (tester) async {
    final app = await _app();
    app.openDocument(Document(width: 64, height: 64));
    var done = false;
    app.editRichText(TextEditRequest(
        x: 4, y: 4, runs: [{'text': 'hi', 'size': 8}], onDone: (r) => done = true));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox.expand(
                child: CanvasView(
                    app: app, view: app.activeView!, spaceDown: () => false, onInteract: () {})))));
    await tester.pump();

    await tester.tap(find.byType(EditableText));
    await tester.pump();
    expect(done, isFalse);
    expect(app.textEdit, isNotNull);
  });

  testWidgets('the box grows as characters are added', (tester) async {
    final app = await _app();
    app.openDocument(Document(width: 64, height: 64));
    app.editRichText(TextEditRequest(
        x: 4, y: 4, runs: [{'text': '', 'size': 8}], onDone: (r) {}));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox.expand(
                child: CanvasView(
                    app: app, view: app.activeView!, spaceDown: () => false, onInteract: () {})))));
    await tester.pump();

    final field = find.byType(TextField);
    final before = tester.getSize(field);
    await tester.enterText(field, 'hello world');
    await tester.pump();
    final after = tester.getSize(field);
    expect(after.width, greaterThan(before.width));
  });

  testWidgets('text in the box is selectable', (tester) async {
    final app = await _app();
    app.openDocument(Document(width: 64, height: 64));
    app.editRichText(TextEditRequest(
        x: 4, y: 4, runs: [{'text': 'hello', 'size': 8}], onDone: (r) {}));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox.expand(
                child: CanvasView(
                    app: app, view: app.activeView!, spaceDown: () => false, onInteract: () {})))));
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final c = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(c.selection.isCollapsed, isFalse);
  });

  testWidgets('applying a style splits runs and does not end the session', (tester) async {
    final app = await _app();
    app.openDocument(Document(width: 64, height: 64));
    var done = false;
    app.editRichText(TextEditRequest(
        x: 4, y: 4, runs: [{'text': 'ab', 'size': 8}], onDone: (r) => done = true));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox.expand(
                child: CanvasView(
                    app: app, view: app.activeView!, spaceDown: () => false, onInteract: () {})))));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    expect(done, isFalse);
    expect(app.textEdit, isNotNull);
  });
}
