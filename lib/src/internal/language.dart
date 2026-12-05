import 'package:mfm_parser/src/internal/core/core.dart';
import 'package:mfm_parser/src/internal/extension/string_extension.dart';
import 'package:mfm_parser/src/internal/twemoji_parser.dart';
import 'package:mfm_parser/src/internal/utils.dart';
import 'package:mfm_parser/src/mfm_parser.dart';
import 'package:mfm_parser/src/node.dart';

final space = Parser<String>(
  handler: (input, index, _) {
    if (index < input.length && isSpace(input.codeUnitAt(index))) {
      return success(index + 1, input[index]);
    }
    return failure();
  },
);

final alphaAndNum = Parser<String>(
  handler: (input, index, _) {
    if (index < input.length && isAlphanumeric(input.codeUnitAt(index))) {
      return success(index + 1, input[index]);
    }
    return failure();
  },
);

final newLine = Parser<String>(
  handler: (input, index, _) {
    if (index < input.length) {
      final code = input.codeUnitAt(index);
      if (code == crCode) {
        if (index + 1 < input.length && input.codeUnitAt(index + 1) == lfCode) {
          return success(index + 2, '\r\n');
        } else {
          return success(index + 1, '\r');
        }
      } else if (code == lfCode) {
        return success(index + 1, '\n');
      }
    }
    return failure();
  },
  firstChars: {lfCode, crCode},
);

Parser<dynamic> seqOrText(List<Parser<dynamic>> parsers) {
  return Parser(
    handler: (input, index, state) {
      final accum = <dynamic>[];
      var latestIndex = index;
      for (var i = 0; i < parsers.length; i++) {
        final result = parsers[i].handler(input, latestIndex, state);
        switch (result) {
          case Success(:final value, :final index):
            accum.add(value);
            latestIndex = index;
          case Failure():
            if (latestIndex == index) {
              return failure();
            } else {
              return success(latestIndex, input.slice(index, latestIndex));
            }
        }
      }
      return success(latestIndex, accum);
    },
  );
}

Parser<void> notLinkLabel = Parser(
  handler: (_, index, state) {
    return (!state.linkLabel) ? success(index, null) : failure();
  },
);

bool alphaAndNumBefore(String input, int index) {
  return index > 0 && isAlphanumeric(input.codeUnitAt(index - 1));
}

int trailingLength(String text, String chars) {
  var length = 0;
  while (length < text.length &&
      chars.contains(text[text.length - 1 - length])) {
    length += 1;
  }
  return length;
}

bool nestable(FullParserOpts state) {
  if (state.nestBudget case final nestBudget?) {
    if (nestBudget <= 0) {
      return false;
    } else {
      state.nestBudget = nestBudget - 1;
    }
  }
  return state.depth < state.nestLimit;
}

Parser<dynamic> nest(Parser<dynamic> parser, {Parser<dynamic>? fallback}) {
  final fallbackParser = fallback ?? char;
  return Parser(
    handler: (input, index, state) {
      state.depth++;
      Result<dynamic> result = nestable(state)
          ? parser.handler(input, index, state)
          : failure();
      if (result is! Success) {
        result = fallbackParser.handler(input, index, state);
      }
      state.depth--;
      return result;
    },
  );
}

Parser<T> block<T>(int newLines, String mark, Parser<T> parser) {
  final markCode = mark.codeUnitAt(0);
  return Parser<T>(
    handler: (input, index, state) {
      var start = index;
      for (var i = 0; i < newLines; i++) {
        if (start >= input.length) {
          break;
        }
        final code = input.codeUnitAt(start);
        if (code == crCode) {
          if (start + 1 < input.length &&
              input.codeUnitAt(start + 1) == lfCode) {
            start += 2;
          } else {
            start += 1;
          }
        } else if (code == lfCode) {
          start += 1;
        } else {
          break;
        }
      }
      if (start >= input.length || input.codeUnitAt(start) != markCode) {
        return failure();
      }
      return parser.handler(input, index, state);
    },
  );
}

final language = Language();

class Language({bool trace = false}) {
  late final Map<String, Parser<dynamic>> _l;
  Parser<List<dynamic>> get fullParser => _l["full"]!.many(0);
  Parser<List<dynamic>> get simpleParser => _l["simple"]!.many(0);
  Parser<dynamic> get quote => _l["quote"]!;
  Parser<dynamic> get big => _l["big"]!;
  Parser<dynamic> get boldAsta => _l["boldAsta"]!;
  Parser<dynamic> get boldTag => _l["boldTag"]!;
  Parser<dynamic> get text => _l["text"]!;
  Parser<dynamic> get inline => _l["inline"]!;
  Parser<dynamic> get boldUnder => _l["boldUnder"]!;
  Parser<dynamic> get smallTag => _l["smallTag"]!;
  Parser<dynamic> get italicTag => _l["italicTag"]!;
  Parser<dynamic> get italicAsta => _l["italicAsta"]!;
  Parser<dynamic> get italicUnder => _l["italicUnder"]!;
  Parser<dynamic> get codeBlock => _l["codeBlock"]!;
  Parser<dynamic> get strikeTag => _l["strikeTag"]!;
  Parser<dynamic> get strikeWave => _l["strikeWave"]!;
  Parser<dynamic> get emojiCode => _l["emojiCode"]!;
  Parser<dynamic> get mathBlock => _l["mathBlock"]!;
  Parser<dynamic> get centerTag => _l["centerTag"]!;
  Parser<dynamic> get plainTag => _l["plainTag"]!;
  Parser<dynamic> get inlineCode => _l["inlineCode"]!;
  Parser<dynamic> get mathInline => _l["mathInline"]!;
  Parser<dynamic> get mention => _l["mention"]!;
  Parser<dynamic> get fn => _l["fn"]!;
  Parser<dynamic> get hashTag => _l["hashtag"]!;
  Parser<dynamic> get link => _l["link"]!;
  Parser<dynamic> get url => _l["url"]!;
  Parser<dynamic> get urlAlt => _l["urlAlt"]!;
  Parser<dynamic> get unicodeEmoji => _l["unicodeEmoji"]!;
  Parser<dynamic> get search => _l["search"]!;

  this {
    _l = createLanguage({
      "full": () => alt([
        unicodeEmoji,
        first("\r\n<", block(1, "<", centerTag)),
        first("<", smallTag),
        first("<", plainTag),
        first("<", boldTag),
        first("<", italicTag),
        first("<", strikeTag),
        first("<", urlAlt),
        first("*", big),
        first("*", boldAsta),
        first("*", italicAsta),
        first("_", boldUnder),
        first("_", italicUnder),
        first("\r\n`", block(1, "`", codeBlock)),
        first("`", inlineCode),
        first("\r\n>", block(2, ">", quote)),
        first("\r\n\\", block(1, "\\", mathBlock)),
        first(r"\", mathInline),
        first("~", strikeWave),
        first(r"$", fn),
        first("@", mention),
        first("#", hashTag),
        first(":", emojiCode),
        first("?[", link),
        first("h", url),
        search,
        text,
      ]),
      "simple": () => alt([
        unicodeEmoji,
        first(":", emojiCode),
        first("<", plainTag),
        text,
      ]),
      "inline": () => alt([
        unicodeEmoji,
        first("<", smallTag),
        first("<", plainTag),
        first("<", boldTag),
        first("<", italicTag),
        first("<", strikeTag),
        first("<", urlAlt),
        first("*", big),
        first("*", boldAsta),
        first("*", italicAsta),
        first("_", boldUnder),
        first("_", italicUnder),
        first("`", inlineCode),
        first(r"\", mathInline),
        first("~", strikeWave),
        first(r"$", fn),
        first("@", mention),
        first("#", hashTag),
        first(":", emojiCode),
        first("?[", link),
        first("h", url),
        text,
      ]),
      "quote": () {
        final line = Parser<String>(
          handler: (input, index, _) {
            var i = index;
            while (i < input.length && !isNewLine(input.codeUnitAt(i))) {
              i++;
            }
            return success(i, input.substring(index, i));
          },
        );
        final lines = seq([
          str(">"),
          space.option(),
          line,
        ], select: 2).sep(newLine, 1);

        final parser = seq([
          newLine.option(),
          newLine.option(),
          lineBegin,
          lines,
          newLine.option(),
          newLine.option(),
        ], select: 3);

        return Parser<MfmQuote>(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }

            final Success(value: List<dynamic> contents, index: quoteIndex) =
                result;

            if (contents.length == 1 && (contents[0] as String).isEmpty) {
              return failure();
            }

            final contentParser = nest(fullParser).many(0);
            final contentResult = contentParser.handler(
              contents.join("\n"),
              0,
              state,
            );

            if (contentResult is! Success<List<dynamic>>) {
              return failure();
            }

            return success(
              quoteIndex,
              MfmQuote(children: mergeText(contentResult.value)),
            );
          },
        );
      },
      "codeBlock": () {
        final mark = str("```");
        return seq([
          newLine.option(),
          lineBegin,
          mark,
          except(char, newLine).many(0),
          newLine,
          until(seq([newLine, mark, lineEnd]), 1),
          newLine,
          mark,
          lineEnd,
          newLine.option(),
        ]).map((result) {
          final lang = ((result as List<dynamic>)[3] as List<dynamic>)
              .join()
              .trim();
          final code = result[5] as String;

          return MfmCodeBlock(code: code, lang: lang.isNotEmpty ? lang : null);
        });
      },
      "mathBlock": () {
        final open = str(r"\[");
        final close = str(r"\]");

        return seq([
          newLine.option(),
          lineBegin,
          open,
          newLine.option(),
          until(seq([newLine.option(), close]), 1),
          newLine.option(),
          close,
          lineEnd,
          newLine.option(),
        ], select: 4).map((result) {
          return MfmMathBlock(formula: result as String);
        });
      },
      "centerTag": () {
        final open = str("<center>");
        final close = str("</center>");

        return seq([
          newLine.option(),
          lineBegin,
          open,
          newLine.option(),
          manyThen(
            nest(inline),
            seq([newLine.option(), close]),
            seq([newLine.option(), close, lineEnd, newLine.option()]),
            1,
          ),
        ], select: 4).map((result) {
          return MfmCenter(
            children: mergeText(
              (result as ManyThenItems<dynamic, dynamic>).items,
            ).cast<MfmInline>(),
          );
        });
      },
      "big": () {
        final mark = str("***");
        return seqOrText([mark, except(nest(inline), mark).many(1), mark]).map((
          result,
        ) {
          if (result is String) {
            return result;
          }
          return MfmFn(
            name: "tada",
            args: {},
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>),
          );
        });
      },
      "text": () {
        return Parser<String>(
          handler: (input, index, _) {
            if (index >= input.length) {
              return failure();
            }
            final end = isNewLine(input.codeUnitAt(index))
                ? index + 1
                : plainTextEnd(input, index + 1);
            return success(end, input.substring(index, end));
          },
        );
      },
      "boldAsta": () {
        final mark = str("**");
        return seqOrText([mark, except(nest(inline), mark).many(1), mark]).map((
          result,
        ) {
          if (result is String) return result;
          return MfmBold(
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>)
                .cast<MfmInline>(),
          );
        });
      },
      "boldTag": () {
        final open = str("<b>");
        final close = str("</b>");

        return seqOrText([
          open,
          except(nest(inline), close).many(1),
          close,
        ]).map((result) {
          if (result is String) return result;
          return MfmBold(
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>)
                .cast<MfmInline>(),
          );
        });
      },
      "boldUnder": () {
        final mark = str("__");
        return seq([
          mark,
          alt([alphaAndNum, space]).many(1),
          mark,
        ], select: 1).map(
          (result) => MfmBold(
            children: [MfmText(text: (result as List<String>).join())],
          ),
        );
      },
      "smallTag": () {
        final open = str("<small>");
        final close = str("</small>");
        return seqOrText([
          open,
          except(nest(inline), close).many(1),
          close,
        ]).map((result) {
          if (result is String) return result;
          return MfmSmall(
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>)
                .cast<MfmInline>(),
          );
        });
      },
      "italicTag": () {
        final open = str("<i>");
        final close = str("</i>");
        return seqOrText([
          open,
          except(nest(inline), close).many(1),
          close,
        ]).map((result) {
          if (result is String) return result;
          return MfmItalic(
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>)
                .cast<MfmInline>(),
          );
        });
      },
      "italicAsta": () {
        final mark = str("*");
        final parser = seq([
          mark,
          alt([alphaAndNum, space]).many(1),
          mark,
        ], select: 1);
        return Parser<MfmItalic>(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }
            if (alphaAndNumBefore(input, index)) {
              return failure();
            }
            final Success(:List<String> value, index: resultIndex) = result;
            return success(
              resultIndex,
              MfmItalic(children: [MfmText(text: value.join())]),
            );
          },
        );
      },
      "italicUnder": () {
        final mark = str("_");
        final parser = seq([
          mark,
          alt([alphaAndNum, space]).many(1),
          mark,
        ], select: 1);

        return Parser<MfmItalic>(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }
            if (alphaAndNumBefore(input, index)) {
              return failure();
            }
            final Success(:List<String> value, index: resultIndex) = result;
            return success(
              resultIndex,
              MfmItalic(children: [MfmText(text: value.join())]),
            );
          },
        );
      },
      "strikeTag": () {
        final open = str("<s>");
        final close = str("</s>");

        return seqOrText([
          open,
          except(nest(inline), close).many(1),
          close,
        ]).map((result) {
          if (result is String) {
            return result;
          }
          return MfmStrike(
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>)
                .cast<MfmInline>(),
          );
        });
      },
      "strikeWave": () {
        final mark = str("~~");
        return seqOrText([
          mark,
          except(nest(inline), alt([mark, newLine])).many(1),
          mark,
        ]).map((result) {
          if (result is String) return result;
          return MfmStrike(
            children: mergeText((result as List<dynamic>)[1] as List<dynamic>)
                .cast<MfmInline>(),
          );
        });
      },
      "unicodeEmoji": () {
        return Parser<String>(
          handler: (input, index, state) {
            final code = input.codeUnitAt(index);
            if (!mayBeEmojiStart(code)) {
              return failure();
            }
            return regexp(twemojiParser).handler(input, index, state);
          },
        ).map(
          (content) =>
              content == "\uFE0F" ? content : MfmUnicodeEmoji(emoji: content),
        );
      },
      "emojiCode": () {
        final side = notMatch(alphaAndNum);
        final mark = str(":");
        return seq([
          alt([lineBegin, side]),
          mark,
          regexp(RegExp("[a-zA-Z0-9_+-]+")),
          mark,
          alt([lineEnd, side]),
        ], select: 2).map((name) => MfmEmojiCode(name: name as String));
      },
      "plainTag": () {
        final open = str("<plain>");
        final close = str("</plain>");

        return seq([
          open,
          newLine.option(),
          until(seq([newLine.option(), close]), 1),
          newLine.option(),
          close,
        ], select: 2).map((result) => MfmPlain(text: result as String));
      },
      "fn": () {
        final fnName = regexp(RegExp("[a-zA-Z0-9_]+"));

        final arg =
            seq([
              regexp(RegExp("[a-zA-Z0-9_]+")),
              seq([
                str("="),
                regexp(RegExp("[a-zA-Z0-9_.-]+")),
              ], select: 1).option(),
            ]).map((result) {
              return (
                k: (result as List<dynamic>)[0] as String,
                v: (result[1] != null) ? result[1] as String : "",
              );
            });

        final args = seq([str("."), arg.sep(str(","), 1)], select: 1).map((
          pairs,
        ) {
          final result = <String, String>{};
          for (final pair in pairs as List<({String k, String v})>) {
            result[pair.k] = pair.v;
          }
          return result;
        });

        final fnClose = str("]");

        return seqOrText([
          str(r"$["),
          fnName,
          args.option(),
          str(" "),
          except(nest(inline), fnClose).many(1),
          fnClose,
        ]).map((result) {
          if (result is String) {
            return result;
          }
          final name = (result as List<dynamic>)[1];
          final args = result[2] as Map<String, String>?;
          final content = result[4] as List<dynamic>;
          return MfmFn(
            name: name as String,
            args: args ?? {},
            children: mergeText(content),
          );
        });
      },
      "inlineCode": () {
        final mark = str("`");
        return seq([
          mark,
          until(alt([mark, str("´"), newLine]), 1),
          mark,
        ], select: 1).map((result) => MfmInlineCode(code: result as String));
      },
      "mathInline": () {
        final open = str(r"\(");
        final close = str(r"\)");
        return seq([
          open,
          until(alt([close, newLine]), 1),
          close,
        ], select: 1).map((result) => MfmMathInline(formula: result as String));
      },
      "mention": () {
        final parser = seq([
          notLinkLabel,
          str("@"),
          regexp(RegExp("[a-zA-Z0-9_.-]+")),
          seq([
            str("@"),
            regexp(RegExp("[a-zA-Z0-9_.-]+")),
          ], select: 1).option(),
        ]);

        return Parser(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }

            if (alphaAndNumBefore(input, index)) {
              return failure();
            }

            var invalidMention = false;
            final Success(:List<dynamic> value, index: resultIndex) = result;
            final username = value[2] as String;
            final hostname = value[3] as String?;

            var modifiedHost = hostname;
            if (hostname != null) {
              final trailing = trailingLength(hostname, ".-");
              if (trailing > 0) {
                modifiedHost = hostname.slice(0, -trailing);
                if (modifiedHost.isEmpty) {
                  // disallow invalid char only hostname
                  invalidMention = true;
                  modifiedHost = null;
                }
              }
            }
            // remove [.-] of tail of username
            String modifiedName = username;
            final trailing = trailingLength(username, ".-");
            if (trailing > 0) {
              if (modifiedHost == null) {
                modifiedName = username.slice(0, -trailing);
              } else {
                // cannnot to remove tail of username if exist hostname
                invalidMention = true;
              }
            }
            // disallow [.-] of head of username
            if (modifiedName.isEmpty ||
                modifiedName.startsWith(RegExp("[.-]"))) {
              invalidMention = true;
            }
            // disallow [.-] of head of hostname
            if (modifiedHost != null &&
                modifiedHost.startsWith(RegExp("[.-]"))) {
              invalidMention = true;
            }
            // generate a text if mention is invalid
            if (invalidMention) {
              return success(resultIndex, input.slice(index, resultIndex));
            }
            final acct = modifiedHost != null
                ? "@$modifiedName@$modifiedHost"
                : "@$modifiedName";
            return success(
              index + acct.length,
              MfmMention(
                username: modifiedName,
                host: modifiedHost,
                acct: acct,
              ),
            );
          },
        );
      },
      "hashtag": () {
        final mark = str("#");
        final hashTagChar = Parser<String>(
          handler: (input, index, _) {
            if (index < input.length &&
                isHashtagChar(input.codeUnitAt(index))) {
              return success(index + 1, input[index]);
            }
            return failure();
          },
        );
        late final Parser<dynamic> innerItem;
        innerItem = lazy(
          () => alt([
            seq([
              str('('),
              nest(innerItem, fallback: hashTagChar).many(0),
              str(')'),
            ]),
            seq([
              str('['),
              nest(innerItem, fallback: hashTagChar).many(0),
              str(']'),
            ]),
            seq([
              str('「'),
              nest(innerItem, fallback: hashTagChar).many(0),
              str('」'),
            ]),
            seq([
              str('（'),
              nest(innerItem, fallback: hashTagChar).many(0),
              str('）'),
            ]),
            hashTagChar,
          ]),
        );
        final hashTagChars = Parser<String>(
          handler: (input, index, _) {
            var end = index;
            while (end < input.length && isHashtagChar(input.codeUnitAt(end))) {
              end += 1;
            }
            if (end == index) {
              return failure();
            }
            return success(end, input.substring(index, end));
          },
        );
        final topItem = alt([
          seq([
            str('('),
            nest(innerItem, fallback: hashTagChar).many(0),
            str(')'),
          ]),
          seq([
            str('['),
            nest(innerItem, fallback: hashTagChar).many(0),
            str(']'),
          ]),
          seq([
            str('「'),
            nest(innerItem, fallback: hashTagChar).many(0),
            str('」'),
          ]),
          seq([
            str('（'),
            nest(innerItem, fallback: hashTagChar).many(0),
            str('）'),
          ]),
          hashTagChars,
        ]);
        final parser = seq([
          notLinkLabel,
          mark,
          topItem.many(1).text(),
        ], select: 2);
        return Parser(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }
            // check before
            if (alphaAndNumBefore(input, index)) {
              return failure();
            }
            final Success(:String value, index: resultIndex) = result;
            // disallow number only
            if (RegExp(r"^[0-9]+$").hasMatch(value)) {
              return failure();
            }
            return success(resultIndex, MfmHashtag(hashtag: value));
          },
        );
      },
      "link": () {
        final labelInline = Parser(
          handler: (input, index, state) {
            state.linkLabel = true;
            final result = inline.handler(input, index, state);
            state.linkLabel = false;
            return result;
          },
        );
        final urlNoFallback = Parser<MfmUrl>(
          handler: (input, index, state) {
            final result = url.handler(input, index, state);
            if (result case Success(:final MfmUrl value, :final index)) {
              return Success(value: value, index: index);
            }
            return failure();
          },
        );
        final closeLabel = str(']');
        final parser = seq([
          notLinkLabel,
          alt([str('?['), str('[')]),
          manyThen(
            nest(labelInline),
            alt([closeLabel, newLine]),
            seq([
              closeLabel,
              str('('),
              alt([urlAlt, urlNoFallback]),
              str(')'),
            ], select: 2),
            1,
          ),
        ]);
        return Parser<MfmLink>(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }

            final Success(:List<dynamic> value, index: resultIndex) = result;
            final silent = value[1] == '?[';
            final manyThenItems = value[2] as ManyThenItems<dynamic, dynamic>;
            final url = manyThenItems.afterValue as MfmUrl;
            return success(
              resultIndex,
              MfmLink(
                silent: silent,
                url: url.url,
                children: mergeText(manyThenItems.items),
              ),
            );
          },
        );
      },
      "url": () {
        final urlChar = Parser<String>(
          handler: (input, index, _) {
            if (index < input.length && isUrlChar(input.codeUnitAt(index))) {
              return success(index + 1, input[index]);
            }
            return failure();
          },
        );
        late final Parser<dynamic> innerItem;
        innerItem = lazy(
          () => alt([
            seq([
              str('('),
              nest(innerItem, fallback: urlChar).many(0),
              str(')'),
            ]),
            seq([
              str('['),
              nest(innerItem, fallback: urlChar).many(0),
              str(']'),
            ]),
            urlChar,
          ]),
        );
        final urlChars = Parser<String>(
          handler: (input, index, _) {
            var end = index;
            while (end < input.length && isUrlChar(input.codeUnitAt(end))) {
              end += 1;
            }
            if (end == index) {
              return failure();
            }
            return success(end, input.substring(index, end));
          },
        );
        final topItem = alt([
          seq([str('('), nest(innerItem, fallback: urlChar).many(0), str(')')]),
          seq([str('['), nest(innerItem, fallback: urlChar).many(0), str(']')]),
          urlChars,
        ]);
        final parser = seq([
          notLinkLabel,
          regexp(RegExp("https?://")),
          topItem.many(1).text(),
        ]);
        return Parser(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success) {
              return failure();
            }
            final Success(:List<dynamic> value, index: resultIndex) = result;
            var modifiedIndex = resultIndex;
            final schema = value[1] as String;
            var content = value[2] as String;
            // remove the ".," at the right end
            final trailing = trailingLength(content, ".,");
            if (trailing > 0) {
              modifiedIndex -= trailing;
              content = content.slice(0, -trailing);
              if (content.isEmpty) {
                return success(resultIndex, input.slice(index, resultIndex));
              }
            }
            return success(
              modifiedIndex,
              MfmUrl(url: "$schema$content", brackets: false),
            );
          },
        );
      },
      "urlAlt": () {
        final open = str('<');
        final close = str('>');
        final parser = seq([
          notLinkLabel,
          open,
          regexp(RegExp("https?://")),
          until(alt([close, space]), 1),
          close,
        ]).text();
        return Parser<MfmUrl>(
          handler: (input, index, state) {
            final result = parser.handler(input, index, state);
            if (result is! Success<String>) {
              return failure();
            }
            final text = result.value.slice(1, result.value.length - 1);
            return success(result.index, MfmUrl(url: text, brackets: true));
          },
        );
      },
      "search": () {
        final button = alt([
          regexp(RegExp(r"\[(検索|search)\]", caseSensitive: false)),
          regexp(RegExp("(検索|search)", caseSensitive: false)),
        ]);

        final parser =
            seq([
              newLine.option(),
              lineBegin,
              until(
                alt([
                  newLine,
                  seq([space, button, lineEnd]),
                ]),
                1,
              ),
              space,
              button,
              lineEnd,
              newLine.option(),
            ]).map((result) {
              final query = (result as List<dynamic>)[2] as String;
              return MfmSearch(
                query: query,
                content: "$query${result[3]}${result[4]}",
              );
            });

        return Parser<MfmSearch>(
          handler: (input, index, state) {
            if (index >= input.length) {
              return failure();
            }
            final current = input.codeUnitAt(index);
            if (index != 0 &&
                !isNewLine(current) &&
                !isNewLine(input.codeUnitAt(index - 1))) {
              return failure();
            }

            var lineEnd = index + 1;
            if (current == crCode &&
                lineEnd < input.length &&
                input.codeUnitAt(lineEnd) == lfCode) {
              lineEnd += 1;
            }
            while (lineEnd < input.length &&
                !isNewLine(input.codeUnitAt(lineEnd))) {
              lineEnd += 1;
            }
            final last = switch (input.codeUnitAt(lineEnd - 1)) {
              bracketCloseCode when lineEnd - 2 >= 0 => input.codeUnitAt(
                lineEnd - 2,
              ),
              final last => last,
            };
            if (last != lowerHCode && last != upperHCode && last != sakuCode) {
              return failure();
            }
            return parser.handler(input, index, state);
          },
        );
      },
    }, trace: trace);
  }
}
