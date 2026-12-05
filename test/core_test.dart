import 'dart:async';

import 'package:mfm_parser/src/internal/core/core.dart';
import 'package:mfm_parser/src/internal/language.dart';
import 'package:mfm_parser/src/internal/utils.dart';
import 'package:mfm_parser/src/mfm_parser.dart';
import 'package:mfm_parser/src/node.dart';
import 'package:test/test.dart';

FullParserOpts createState() {
  return FullParserOpts(
    nestLimit: 20,
    depth: 0,
    linkLabel: false,
    trace: false,
  );
}

void main() {
  group("core", () {
    group("first", () {
      test("match at the declared chars", () {
        final parser = first("a", str("ab"));
        final result = parser.handler("ab", 0, createState());
        expect(result, isA<Success<String>>());
        expect((result as Success<String>).index, 2);
        expect(result.value, "ab");
      });

      test("fail at other chars", () {
        final parser = first("a", str("b"));
        expect(parser.handler("b", 0, createState()), isA<Failure<String>>());
      });

      test("fail at the end of input", () {
        final parser = first("a", lineEnd);
        expect(parser.handler("a", 1, createState()), isA<Failure<void>>());
      });
    });

    group("alt", () {
      test("skip parsers that cannot start with the current char", () {
        var calls = 0;
        final handler = Parser(
          handler: (_, _, _) {
            calls += 1;
            return success(1, "b");
          },
        );
        final parser = alt([first("a", handler), str("b")]);
        final result = parser.handler("b", 0, createState());
        expect(result, isA<Success<String>>());
        expect((result as Success<String>).index, 1);
        expect(result.value, "b");
        expect(calls, 0);
      });

      test("skip parsers made by first at the end of input", () {
        final parser = alt([first("a", str("a")), lineEnd]);
        final result = parser.handler("a", 1, createState());
        expect(result, isA<Success<dynamic>>());
        expect((result as Success<dynamic>).index, 1);
        expect(result.value, isNull);
      });
    });

    group("until", () {
      test("basic", () {
        final parser = until(str("]"), 1);
        final result = parser.handler("ab]", 0, createState());
        expect(result, isA<Success<String>>());
        expect((result as Success<String>).index, 2);
        expect(result.value, "ab");
      });

      test("reuse the scanned span", () {
        var calls = 0;
        final terminator = Parser(
          handler: (input, index, state) {
            calls += 1;
            return str("]").handler(input, index, state);
          },
        );
        final parser = until(terminator, 1);
        final state = createState();
        final result1 = parser.handler("ab]", 0, state);
        expect(result1, isA<Success<String>>());
        expect((result1 as Success<String>).index, 2);
        expect(result1.value, "ab");
        final callsAfterFirst = calls;
        final result2 = parser.handler("ab]", 1, state);
        expect(result2, isA<Success<String>>());
        expect((result2 as Success<String>).index, 2);
        expect(result2.value, "b");
        expect(calls, callsAfterFirst);
      });

      test("fail if shorter than min", () {
        final parser = until(str("]"), 1);
        expect(parser.handler("]", 0, createState()), isA<Failure<String>>());
      });
    });

    group("manyThen", () {
      test("basic", () {
        final parser = manyThen(char, str("]"), str("]"), 1);
        final result = parser.handler("ab]", 0, createState());
        expect(result, isA<Success<ManyThenItems<String, String>>>());
        expect((result as Success<ManyThenItems<String, String>>).index, 3);
        expect(result.value.items, ["a", "b"]);
        expect(result.value.afterValue, "]");
      });

      test("fail if fewer items than min", () {
        final parser = manyThen(char, str("]"), str("]"), 1);
        expect(
          parser.handler("]", 0, createState()),
          isA<Failure<ManyThenItems<String, String>>>(),
        );
      });

      test("skip the after parser when reaching a known failure", () {
        var calls = 0;
        final after = Parser(
          handler: (input, index, state) {
            calls += 1;
            return str("]").handler(input, index, state);
          },
        );
        final parser = manyThen(char, str("]"), after, 1);
        final state = createState();
        expect(
          parser.handler("xab", 1, state),
          isA<Failure<ManyThenItems<String, String>>>(),
        );
        final callsAfterFirst = calls;
        expect(
          parser.handler("xab", 0, state),
          isA<Failure<ManyThenItems<String, String>>>(),
        );
        expect(calls, callsAfterFirst);
      });

      test("keep failures separately for each state", () {
        final after = Parser<()?>(
          handler: (_, index, state) {
            return state.linkLabel ? success(index, null) : failure();
          },
        );
        final parser = manyThen(char, str("]"), after, 1);
        final state = createState();
        expect(
          parser.handler("ab", 0, state),
          isA<Failure<ManyThenItems<String, ()?>>>(),
        );
        state.linkLabel = true;
        final result = parser.handler("ab", 0, state);
        expect(result, isA<Success<ManyThenItems<String, ()?>>>());
        expect((result as Success<ManyThenItems<String, ()?>>).index, 2);
        expect(result.value.items, ["a", "b"]);
        expect(result.value.afterValue, isNull);
      });
    });

    group("createLanguage", () {
      test("log the calls of the rules when trace is enabled", () {
        final lines = <String>[];
        runZoned(
          () {
            final lang = createLanguage({"a": () => str("a")}, trace: true);
            final state = createState();
            state.trace = true;
            lang["a"]!.handler("a", 0, state);
            lang["a"]!.handler("b", 0, state);
          },
          zoneSpecification: ZoneSpecification(
            print: (self, parent, zone, line) => lines.add(line),
          ),
        );
        expect(lines, [
          "0     enter a",
          "0:1   match a",
          "0     enter a",
          "0     fail a",
        ]);
      });

      test("do not log the calls of the rules when trace is disabled", () {
        final lines = <String>[];
        runZoned(
          () {
            final lang = createLanguage({"a": () => str("a")});
            final state = createState();
            state.trace = true;
            lang["a"]!.handler("a", 0, state);
            lang["a"]!.handler("b", 0, state);
          },
          zoneSpecification: ZoneSpecification(
            print: (self, parent, zone, line) => lines.add(line),
          ),
        );
        expect(lines, isEmpty);
      });

      test("throw if the syntax does not return a parser", () {
        final lang = createLanguage({"a": () => null});
        expect(
          () => lang["a"]!.handler("a", 0, createState()),
          throwsA(
            predicate(
              (error) =>
                  error.toString().contains("syntax must return a parser."),
            ),
          ),
        );
      });
    });
  });

  group("nest budget", () {
    test("nest while the budget remains", () {
      const input = "**<i>a</i>**";
      final state = createState();
      state.nestBudget = 2;
      final result = language.fullParser.handler(input, 0, state);
      expect(result, isA<Success<List<dynamic>>>());
      expect(
        mergeText((result as Success<List<dynamic>>).value),
        orderedEquals([
          const MfmBold(
            children: [
              MfmItalic(children: [MfmText(text: "a")]),
            ],
          ),
        ]),
      );
    });

    test("stop nesting once the budget runs out", () {
      const input = "**<i>a</i>**";
      final state = createState();
      state.nestBudget = 0;
      final result = language.fullParser.handler(input, 0, state);
      expect(result, isA<Success<List<dynamic>>>());
      expect(
        mergeText((result as Success<List<dynamic>>).value),
        orderedEquals([
          const MfmBold(children: [MfmText(text: "<i>a</i>")]),
        ]),
      );
    });

    test("no limit without the budget", () {
      const input = "**<i>a</i>**";
      final result = language.fullParser.handler(input, 0, createState());
      expect(result, isA<Success<List<dynamic>>>());
      expect(
        mergeText((result as Success<List<dynamic>>).value),
        orderedEquals([
          const MfmBold(
            children: [
              MfmItalic(children: [MfmText(text: "a")]),
            ],
          ),
        ]),
      );
    });
  });

  group("mergeText", () {
    test("merges adjacent strings and text nodes into one text node", () {
      final nodes = [
        "a",
        const MfmText(text: "b"),
        ["c", const MfmText(text: "d")],
        const MfmBold(children: [MfmText(text: "e")]),
        const MfmText(text: "f"),
        "g",
      ];
      expect(
        mergeText(nodes),
        orderedEquals([
          const MfmText(text: "abcd"),
          const MfmBold(children: [MfmText(text: "e")]),
          const MfmText(text: "fg"),
        ]),
      );
    });

    test("makes no text node when there is no text", () {
      expect(mergeText([]), isEmpty);
      expect(
        mergeText([
          const MfmBold(children: [MfmText(text: "a")]),
          [
            const MfmItalic(children: [MfmText(text: "b")]),
          ],
        ]),
        orderedEquals([
          const MfmBold(children: [MfmText(text: "a")]),
          const MfmItalic(children: [MfmText(text: "b")]),
        ]),
      );
    });
  });

  group("except", () {
    test("match unless the stop matches", () {
      final parser = except(char, str("b"));
      final matched = parser.handler("ab", 0, createState());
      expect(matched, isA<Success<String>>());
      expect((matched as Success<String>).index, 1);
      expect(matched.value, "a");
      expect(parser.handler("ab", 1, createState()), isA<Failure<String>>());
    });
  });

  group("plain text runs", () {
    test("stops before 1⃣", () {
      const emoji = "1⃣";
      const input = "12あ$emoji後";
      final result = language.text.handler(input, 0, createState());
      expect(result, isA<Success<String>>());
      expect((result as Success<String>).index, 3);
      expect(result.value, "12あ");
      const expected = [
        MfmText(text: "12あ"),
        MfmUnicodeEmoji(emoji: emoji),
        MfmText(text: "後"),
      ];
      expect(parse(input), orderedEquals(expected));
      expect(parseSimple(input), orderedEquals(expected));
    });

    test("stops before 1️⃣", () {
      const emoji = "1️⃣";
      const input = "12あ$emoji後";
      final result = language.text.handler(input, 0, createState());
      expect(result, isA<Success<String>>());
      expect((result as Success<String>).index, 3);
      expect(result.value, "12あ");
      const expected = [
        MfmText(text: "12あ"),
        MfmUnicodeEmoji(emoji: emoji),
        MfmText(text: "後"),
      ];
      expect(parse(input), orderedEquals(expected));
      expect(parseSimple(input), orderedEquals(expected));
    });

    test("stops before #️⃣", () {
      const emoji = "#️⃣";
      const input = "12あ$emoji後";
      final result = language.text.handler(input, 0, createState());
      expect(result, isA<Success<String>>());
      expect((result as Success<String>).index, 3);
      expect(result.value, "12あ");
      const expected = [
        MfmText(text: "12あ"),
        MfmUnicodeEmoji(emoji: emoji),
        MfmText(text: "後"),
      ];
      expect(parse(input), orderedEquals(expected));
      expect(parseSimple(input), orderedEquals(expected));
    });

    test("stops before *️⃣", () {
      const emoji = "*️⃣";
      const input = "12あ$emoji後";
      final result = language.text.handler(input, 0, createState());
      expect(result, isA<Success<String>>());
      expect((result as Success<String>).index, 3);
      expect(result.value, "12あ");
      const expected = [
        MfmText(text: "12あ"),
        MfmUnicodeEmoji(emoji: emoji),
        MfmText(text: "後"),
      ];
      expect(parse(input), orderedEquals(expected));
      expect(parseSimple(input), orderedEquals(expected));
    });

    test("stops before ☺️", () {
      const emoji = "☺️";
      const input = "12あ$emoji後";
      final result = language.text.handler(input, 0, createState());
      expect(result, isA<Success<String>>());
      expect((result as Success<String>).index, 3);
      expect(result.value, "12あ");
      const expected = [
        MfmText(text: "12あ"),
        MfmUnicodeEmoji(emoji: emoji),
        MfmText(text: "後"),
      ];
      expect(parse(input), orderedEquals(expected));
      expect(parseSimple(input), orderedEquals(expected));
    });

    test("stops before 👁️‍🗨️", () {
      const emoji = "👁️‍🗨️";
      const input = "12あ$emoji後";
      final result = language.text.handler(input, 0, createState());
      expect(result, isA<Success<String>>());
      expect((result as Success<String>).index, 3);
      expect(result.value, "12あ");
      const expected = [
        MfmText(text: "12あ"),
        MfmUnicodeEmoji(emoji: emoji),
        MfmText(text: "後"),
      ];
      expect(parse(input), orderedEquals(expected));
      expect(parseSimple(input), orderedEquals(expected));
    });

    test("fail at the end of the input", () {
      expect(
        language.text.handler("text", 4, createState()),
        isA<Failure<String>>(),
      );
    });
  });

  group("first chars", () {
    test("str, seq and alt declare the ascii chars they can start with", () {
      expect(str("ab").firstChars, unorderedEquals("a".codeUnits));
      expect(str("あ").firstChars, isNull);
      expect(seq([str("a"), char]).firstChars, unorderedEquals("a".codeUnits));
      expect(seq([char, str("a")]).firstChars, isNull);
      expect(
        alt([str("a"), newLine]).firstChars,
        unorderedEquals("a\r\n".codeUnits),
      );
      expect(alt([str("a"), char]).firstChars, isNull);
      expect(str("a").option().firstChars, isNull);
    });

    test("until stops only where the terminator matches", () {
      final state = createState();
      final result1 = until(
        seq([str("b"), str("c")]),
        1,
      ).handler("abあbc", 0, state);
      expect(result1, isA<Success<String>>());
      expect((result1 as Success<String>).index, 3);
      expect(result1.value, "abあ");
      final result2 = until(
        alt([str("あ"), str("c")]),
        1,
      ).handler("abあbc", 0, state);
      expect(result2, isA<Success<String>>());
      expect((result2 as Success<String>).index, 2);
      expect(result2.value, "ab");
    });
  });
}
