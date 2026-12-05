// 把两套公版圣经切成 App 可直接读的资源：
//   中文《和合本》（简体，CUV，1919）
//   英文 World English Bible（WEB，公有领域）
//
// 经文来源：https://github.com/seven1m/open-bibles
//
// 用法：node tool/build_bible_assets.mjs
// 产物：
//   assets/bible/01.json … 66.json      中文，每卷 [[第1节, 第2节…], …]
//   assets/bible/en/01.json … 66.json   英文，格式同上
//   lib/data/bible_books.dart           66 卷的中英文名、简称、约别、章数

import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { tmpdir } from 'node:os';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');

const SOURCES = {
  zh: {
    url: 'https://raw.githubusercontent.com/seven1m/open-bibles/master/chi-cuv-simp.usfx.xml',
    cache: 'cuv-simp.usfx.xml',
  },
  en: {
    url: 'https://raw.githubusercontent.com/seven1m/open-bibles/master/eng-web.usfx.xml',
    cache: 'eng-web.usfx.xml',
  },
};

// 66 卷：USFX 代码、中文名、中文简称、英文名、英文简称、约别
const BOOKS = [
  ['GEN', '创世记', '创', 'Genesis', 'Gen', 'old'],
  ['EXO', '出埃及记', '出', 'Exodus', 'Exod', 'old'],
  ['LEV', '利未记', '利', 'Leviticus', 'Lev', 'old'],
  ['NUM', '民数记', '民', 'Numbers', 'Num', 'old'],
  ['DEU', '申命记', '申', 'Deuteronomy', 'Deut', 'old'],
  ['JOS', '约书亚记', '书', 'Joshua', 'Josh', 'old'],
  ['JDG', '士师记', '士', 'Judges', 'Judg', 'old'],
  ['RUT', '路得记', '得', 'Ruth', 'Ruth', 'old'],
  ['1SA', '撒母耳记上', '撒上', '1 Samuel', '1Sam', 'old'],
  ['2SA', '撒母耳记下', '撒下', '2 Samuel', '2Sam', 'old'],
  ['1KI', '列王纪上', '王上', '1 Kings', '1Kgs', 'old'],
  ['2KI', '列王纪下', '王下', '2 Kings', '2Kgs', 'old'],
  ['1CH', '历代志上', '代上', '1 Chronicles', '1Chr', 'old'],
  ['2CH', '历代志下', '代下', '2 Chronicles', '2Chr', 'old'],
  ['EZR', '以斯拉记', '拉', 'Ezra', 'Ezra', 'old'],
  ['NEH', '尼希米记', '尼', 'Nehemiah', 'Neh', 'old'],
  ['EST', '以斯帖记', '斯', 'Esther', 'Esth', 'old'],
  ['JOB', '约伯记', '伯', 'Job', 'Job', 'old'],
  ['PSA', '诗篇', '诗', 'Psalms', 'Ps', 'old'],
  ['PRO', '箴言', '箴', 'Proverbs', 'Prov', 'old'],
  ['ECC', '传道书', '传', 'Ecclesiastes', 'Eccl', 'old'],
  ['SNG', '雅歌', '歌', 'Song of Songs', 'Song', 'old'],
  ['ISA', '以赛亚书', '赛', 'Isaiah', 'Isa', 'old'],
  ['JER', '耶利米书', '耶', 'Jeremiah', 'Jer', 'old'],
  ['LAM', '耶利米哀歌', '哀', 'Lamentations', 'Lam', 'old'],
  ['EZK', '以西结书', '结', 'Ezekiel', 'Ezek', 'old'],
  ['DAN', '但以理书', '但', 'Daniel', 'Dan', 'old'],
  ['HOS', '何西阿书', '何', 'Hosea', 'Hos', 'old'],
  ['JOL', '约珥书', '珥', 'Joel', 'Joel', 'old'],
  ['AMO', '阿摩司书', '摩', 'Amos', 'Amos', 'old'],
  ['OBA', '俄巴底亚书', '俄', 'Obadiah', 'Obad', 'old'],
  ['JON', '约拿书', '拿', 'Jonah', 'Jonah', 'old'],
  ['MIC', '弥迦书', '弥', 'Micah', 'Mic', 'old'],
  ['NAM', '那鸿书', '鸿', 'Nahum', 'Nah', 'old'],
  ['HAB', '哈巴谷书', '哈', 'Habakkuk', 'Hab', 'old'],
  ['ZEP', '西番雅书', '番', 'Zephaniah', 'Zeph', 'old'],
  ['HAG', '哈该书', '该', 'Haggai', 'Hag', 'old'],
  ['ZEC', '撒迦利亚书', '亚', 'Zechariah', 'Zech', 'old'],
  ['MAL', '玛拉基书', '玛', 'Malachi', 'Mal', 'old'],
  ['MAT', '马太福音', '太', 'Matthew', 'Matt', 'new'],
  ['MRK', '马可福音', '可', 'Mark', 'Mark', 'new'],
  ['LUK', '路加福音', '路', 'Luke', 'Luke', 'new'],
  ['JHN', '约翰福音', '约', 'John', 'John', 'new'],
  ['ACT', '使徒行传', '徒', 'Acts', 'Acts', 'new'],
  ['ROM', '罗马书', '罗', 'Romans', 'Rom', 'new'],
  ['1CO', '哥林多前书', '林前', '1 Corinthians', '1Cor', 'new'],
  ['2CO', '哥林多后书', '林后', '2 Corinthians', '2Cor', 'new'],
  ['GAL', '加拉太书', '加', 'Galatians', 'Gal', 'new'],
  ['EPH', '以弗所书', '弗', 'Ephesians', 'Eph', 'new'],
  ['PHP', '腓立比书', '腓', 'Philippians', 'Phil', 'new'],
  ['COL', '歌罗西书', '西', 'Colossians', 'Col', 'new'],
  ['1TH', '帖撒罗尼迦前书', '帖前', '1 Thessalonians', '1Th', 'new'],
  ['2TH', '帖撒罗尼迦后书', '帖后', '2 Thessalonians', '2Th', 'new'],
  ['1TI', '提摩太前书', '提前', '1 Timothy', '1Tim', 'new'],
  ['2TI', '提摩太后书', '提后', '2 Timothy', '2Tim', 'new'],
  ['TIT', '提多书', '多', 'Titus', 'Titus', 'new'],
  ['PHM', '腓利门书', '门', 'Philemon', 'Phlm', 'new'],
  ['HEB', '希伯来书', '来', 'Hebrews', 'Heb', 'new'],
  ['JAS', '雅各书', '雅', 'James', 'Jas', 'new'],
  ['1PE', '彼得前书', '彼前', '1 Peter', '1Pet', 'new'],
  ['2PE', '彼得后书', '彼后', '2 Peter', '2Pet', 'new'],
  ['1JN', '约翰一书', '约一', '1 John', '1Jn', 'new'],
  ['2JN', '约翰二书', '约二', '2 John', '2Jn', 'new'],
  ['3JN', '约翰三书', '约三', '3 John', '3Jn', 'new'],
  ['JUD', '犹大书', '犹', 'Jude', 'Jude', 'new'],
  ['REV', '启示录', '启', 'Revelation', 'Rev', 'new'],
];

const ENTITIES = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
};

function decode(text) {
  return text.replace(/&(#x?[0-9a-fA-F]+|[a-zA-Z]+);/g, (whole, code) => {
    if (code[0] === '#') {
      const num =
        code[1] === 'x' || code[1] === 'X'
          ? parseInt(code.slice(2), 16)
          : parseInt(code.slice(1), 10);
      return Number.isFinite(num) ? String.fromCodePoint(num) : whole;
    }
    return ENTITIES[code] ?? whole;
  });
}

function cleanVerse(raw) {
  const withoutNotes = raw
    .replace(/<f\b[\s\S]*?<\/f>/g, '')
    .replace(/<x\b[\s\S]*?<\/x>/g, '');
  return decode(withoutNotes.replace(/<[^>]+>/g, ''))
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

async function loadSource({ url, cache }) {
  const cached = join(tmpdir(), cache);
  if (existsSync(cached)) return readFile(cached, 'utf8');
  console.log(`下载 ${url.split('/').pop()} …`);
  const response = await fetch(url);
  if (!response.ok) throw new Error(`下载失败 HTTP ${response.status}`);
  const xml = await response.text();
  await writeFile(cached, xml);
  return xml;
}

// 返回 Map<USFX 代码, 章节数组>。源文件里还有卷首说明、次经、附录，只取书表里的 66 卷。
const CANONICAL = new Set(BOOKS.map(([code]) => code));

function parseBooks(xml) {
  const books = new Map();
  for (const match of xml.matchAll(/<book id="([^"]+)">([\s\S]*?)<\/book>/g)) {
    const [, code, body] = match;
    if (!CANONICAL.has(code)) continue;
    books.set(code, parseBook(code, body));
  }
  return books;
}

function parseBook(code, body) {
  const chapterParts = body.split(/<c id="\d+"\s*\/>/).slice(1);
  if (chapterParts.length === 0) throw new Error(`${code} 没有章节`);
  return chapterParts.map((part, chapterIndex) => {
    const verses = [...part.matchAll(/<v id="(\d+)"\s*\/>([\s\S]*?)<ve\s*\/>/g)];
    if (verses.length === 0) {
      throw new Error(`${code} 第 ${chapterIndex + 1} 章没有经文`);
    }
    return verses.map(([, number, raw], verseIndex) => {
      if (Number(number) !== verseIndex + 1) {
        throw new Error(
          `${code} 第 ${chapterIndex + 1} 章第 ${verseIndex + 1} 节编号是 ${number}`,
        );
      }
      // WEB 里个别节是空的（只标了节号，正文是古抄本异文说明），
      // 保留空串占位，保证后面的节号不往前挪；界面会跳过空节。
      return cleanVerse(raw);
    });
  });
}

const [zhXml, enXml] = await Promise.all([
  loadSource(SOURCES.zh),
  loadSource(SOURCES.en),
]);
const zhBooks = parseBooks(zhXml);
const enBooks = parseBooks(enXml);

for (const [code, name] of BOOKS) {
  if (!zhBooks.has(code)) throw new Error(`中文源文件缺 ${name}（${code}）`);
  if (!enBooks.has(code)) throw new Error(`英文源文件缺 ${name}（${code}）`);
  const zhChapters = zhBooks.get(code).length;
  const enChapters = enBooks.get(code).length;
  if (zhChapters !== enChapters) {
    throw new Error(
      `${name} 中英文章数不一致：中文 ${zhChapters}，英文 ${enChapters}`,
    );
  }
}

async function writeEdition(books, relativeDir, label) {
  const dir = join(ROOT, relativeDir);
  await mkdir(dir, { recursive: true });

  let totalChapters = 0;
  let totalVerses = 0;
  const chapterCounts = [];

  for (let index = 0; index < BOOKS.length; index += 1) {
    const [code, name] = BOOKS[index];
    const chapters = books.get(code);
    const id = index + 1;
    totalChapters += chapters.length;
    totalVerses += chapters.reduce((sum, verses) => sum + verses.length, 0);
    chapterCounts.push(chapters.length);
    await writeFile(
      join(dir, String(id).padStart(2, '0') + '.json'),
      JSON.stringify(chapters),
    );
  }

  if (totalChapters !== 1189) {
    throw new Error(`${label} 章数不对：${totalChapters}，应该是 1189`);
  }
  console.log(
    `${label}：${BOOKS.length} 卷 / ${totalChapters} 章 / ${totalVerses} 节`,
  );
  return chapterCounts;
}

const zhChapterCounts = await writeEdition(zhBooks, 'assets/bible', '中文和合本');
const enChapterCounts = await writeEdition(
  enBooks,
  'assets/bible/en',
  '英文 WEB',
);
if (zhChapterCounts.join(',') !== enChapterCounts.join(',')) {
  throw new Error('中英文每卷章数对不上');
}

const dart = `// 由 tool/build_bible_assets.mjs 生成，请勿手改。
//
// 中文：公版《和合本》（简体，CUV，1919）
// 英文：World English Bible（WEB，公有领域）
// 经文来源：https://github.com/seven1m/open-bibles
// 正文：assets/bible/NN.json（中文）、assets/bible/en/NN.json（英文）。

/// 一卷书的基本信息。
class BibleBook {
  const BibleBook({
    required this.id,
    required this.name,
    required this.short,
    required this.nameEn,
    required this.shortEn,
    required this.testament,
    required this.chapters,
  });

  /// 1 = 创世记 … 66 = 启示录。
  final int id;

  /// 中文全名和简称。
  final String name;
  final String short;

  /// 英文全名和简称。
  final String nameEn;
  final String shortEn;

  /// 'old' 旧约 / 'new' 新约。
  final String testament;

  /// 这一卷有多少章。中英文两套经文共用同一个章号。
  final int chapters;

  bool get isOldTestament => testament == 'old';

  String nameFor(bool english) => english ? nameEn : name;

  String shortFor(bool english) => english ? shortEn : short;

  String assetPathFor(bool english) {
    final String idPart = id.toString().padLeft(2, '0');
    return english ? 'assets/bible/en/$idPart.json' : 'assets/bible/$idPart.json';
  }
}

const List<BibleBook> bibleBooks = <BibleBook>[
${BOOKS.map(
  ([, name, short, nameEn, shortEn, testament], index) =>
    `  BibleBook(
    id: ${index + 1},
    name: '${name}',
    short: '${short}',
    nameEn: '${nameEn}',
    shortEn: '${shortEn}',
    testament: '${testament}',
    chapters: ${zhChapterCounts[index]},
  ),`,
).join('\n')}
];

/// 按 id 找书卷；找不到返回 null。
BibleBook? bibleBookById(int id) {
  for (final BibleBook book in bibleBooks) {
    if (book.id == id) return book;
  }
  return null;
}
`;

await writeFile(join(ROOT, 'lib', 'data', 'bible_books.dart'), dart);
console.log('完成：已写入 assets/bible、assets/bible/en 和 lib/data/bible_books.dart');
