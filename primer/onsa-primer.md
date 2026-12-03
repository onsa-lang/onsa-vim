# Onsa 言語の要約（primer）

- 対象: Onsa 言語仕様 Draft 0.3 と、コンパイラ `onsa 0.1.0`（`std 0.1.0`）。2026-12-03 に仕様から作った。
- 用途: コーディングエージェントが Onsa のコードを正しく書くための要約。仕様の `onsa primer` が実装されたら、その出力に差し替える（onsa-vim の `SPEC.md` §9）。
- 規範は言語仕様（onsalang リポジトリの `spec/`）とコンパイラの診断である。この要約と食い違うときはコンパイラに従う。細部は `onsa explain <コード>` と仕様で引く。
- `onsa` のコードブロックは全て、そのまま `onsa check`・`onsa fmt --check`・`onsa test` を通る（onsa-vim の `test/check_primer.sh` で確かめている）。誤りの例は `text` のブロックに置く。
- 「（この版では未対応）」は、仕様にあるが `onsa 0.1.0` が E0200 で拒むもの。

## 0. まず守ること

1. 書いたら必ず `onsa check --json` を走らせ、診断の `fixes` を当てて検査し直す。診断が 0 になったら `onsa fmt <ファイル>` と `onsa test` まで通す（§6.2）。`check` が通っても `onsa test` で E0200 になる書き方がある（§7.4）。
2. 型の名前は組込みも `UpperCamel`（`I32` `F32` `Bool`）、型引数は `[T]`、式の中の型引数は `::[T]`、パスの区切りは `.`。`;` とブロックコメントは書かない（§1.8、§2.8）。
3. 全ての `fn`・`flow` の引数と返り値に型を書く。ヒープを使うなら `uses {Alloc}`。この版の効果行に書けるのは `Alloc` だけ（§3.5）。
4. 浮動小数のリテラルに既定の型は無く、整数のリテラルは浮動小数にならない（`2.0 * x`）。暗黙の数の変換は無い（§1.3、§1.7）。
5. flow のインスタンスと遅延は `~` を付けて呼ぶ（`saw~(f0)`、`prev~(^y)`）。状態を持つものを `if` の枝に書かない（§4）。
6. この版では、`Str` などの Shared 型の値（文字列の補間を含む）、関数値、`array.from_fn` の引数以外の無名関数、trait の宣言、値になる複雑な `match` は使わない（§7.4）。文字は出力できない（`Stdout` に操作が無い）。

## 1. 原則・字句・演算子

### 1.1 書き方に効く原則
- **一つの意図に書き方は一つ。** 糖衣や別名は無く、他の言語の書き方は通らない（多くは E0020 で修正候補が出る）。§1.8 の表の右の形で書く。
- **見た目は意味が同じときだけ借りる。** 検査を通るコードは Rust / C++ の読み方でも同じ意味になる。意味が違うものは見た目も違う（§1.5 の印）。
- **完全注釈。** 全ての `fn`・`flow` のシグネチャに引数と返り値の型を書き、世界への接触は効果行 `uses {…}` に書く（ヒープ確保も `Alloc`）。推論は本体の中だけ。
- **暗黙の変換は無い。** 型の違う数を混ぜると E0401。`as` か変換関数で揃える（§1.7）。
- 既定（何も書かない形）は安全でありふれた意味で、印は注意の要る所だけに付く（`inout`、`uses {Alloc}`、`~`、`!`）。意味を変えない余分な形（冗長な括弧、`-> ()`、空の `uses {}`、末尾の `return e`）は通るが書かない。

### 1.2 コメント・キーワード・名前
- `//` は行コメント。`///` は直後の宣言（項目、`impl` のメンバ、フィールド、列挙子、flow の入力）の doc。`//!` はファイルの先頭だけ（モジュールの doc）。ブロックコメントは無い。
- 文の前・fn の引数の前・コードの後ろの `///` は E0004（`//` にする）。
- キーワード（全て）: `fn rt flow par struct enum trait impl effect blocking handler handle with uses let var if else match for in while break continue return pub priv use extern unsafe target test assert const type as at inout move self Self true false when reset_if clock ser static`。
- `clock` `ser` `static` は予約だけで、使うと E0200。キーワードを名前にしたいときは末尾に `_`（`in_`、`type_`）。`prev` `delay` `vdelay` `sample_rate` `sample_tick` は flow の組込み名で、flow から見える名前に使えない（E0304）。
- `_` はパターンと引数名では「使わない値」、式の位置では型付きホール（E0421）。

| 種類（違反は lint でなくエラー E0320） | 形 | 例 |
|---|---|---|
| 値・関数・flow・handler・モジュール（ファイル名）・効果行変数 | `snake_case` | `line_count`, `wrap01` |
| 型（組込みも）・trait・効果・列挙子・型パラメータ | `UpperCamel` | `I32`, `F64`, `Bool`, `Char`, `Str`, `Some`, `T` |
| 定数 | `UPPER_SNAKE` | `MAX_VOICES` |

- 識別子は ASCII の英字・数字・`_` だけ。頭の `_`（`_x`）と `__` は書けない。末尾の `_` は一つ書ける。

### 1.3 リテラル
- 整数 `42` `0xFF` `0b1010` `1_000_000`（8 進は無く、`0` 以外は 0 で始めない）。浮動小数 `1.0` `2.5e-3` `48e3`（小数点の両側に数字が要る）。型に収まらない値は E0408。
- **型の接尾辞は無く、型は期待型と推論で決まる。** 整数のリテラルは浮動小数にならない（`x: F32` で `2 * x` は E0401）。整数は決まらなければ `I32`。浮動小数に既定の型は無く、決まらなければ E0405（`var acc = 0.0` ではなく `var acc: F32 = 0.0`）。
- 文字 `'a'`（Unicode スカラ値一つ）。文字列 `"…"`（UTF-8、一行だけ。改行は `\n`）。接頭辞・生の文字列・三重引用・隣接したリテラルの連結は無い。
- エスケープは `\n \t \r \0 \\ \" \' \u{3042}`（16 進 1〜6 桁）の閉じた一覧。
- 補間 `"{…}"` の穴には名前の経路だけ書ける（`{n}` `{p.x}` `{self.gain}` `{t.0}` `{MAX_VOICES}` `{F32.PI}`）。式・呼び出し・添字・書式指定は E0001 なので、`let` で名前を付けてから補間する。値は `Show` を実装する（E0416）。`{` `}` そのものは `{{` `}}`。`"${x}"` は `$` と `{x}`。
- 補間を含む文字列は新しい `Str` を作るので `uses {Alloc}` が要る（E0601）。補間の無いリテラルは要らない。ただし `Str` の値（補間を含む）は、`onsa check` を通っても `onsa test`・`build` で E0200（この版では未対応）なので、文字列は `FixedStr[N]` で組み立てる（§7.2）。`"x".as_bytes()` も（この版では未対応）。
- 配列 `[a, b, c]` `[e; N]`。タプル `(a, b)` は 2 要素以上（`(e)` は括弧で、`(e,)` は E0002）。タプルの添字は `t.0`。

### 1.4 文の区切りと改行
- `;` は使わない。改行で文と項目が終わる。一行に二つの文は書けない。
- 次の行へ続くのは、行末が二項演算子・範囲の記号（`..<` `..=`）・`=`・`->`・属性のときと、次の行が `.`（メソッドの連鎖）か `uses` で始まるときだけ。
- `( )`・`[ ]`・構造体リテラル・`match` の腕・struct / enum の本体・`uses {…}` の中では改行は空白で、要素は `,` で区切る。ただし置き場所の規則は括弧の中でも同じ: 二項演算子と範囲の記号は行末（行頭は E0020）、メンバの `.` は次の行の頭（行末は E0020）、`else` は前の `}` と同じ行、`{` はそれが属する見出しと同じ行（E0003）。
- 空白を置かない所: 呼び出し・添字・型引数の `(` `[` の前、メンバの `.` の前後、後置の `?` の前、前置の `-` `!` の後、印の前後（§1.5）。二項の `-` `+` は両側に空白を置く。違反は E0020。
- 字下げに意味は無い（`onsa fmt` は 2 空白、継続行は 1 段深く）。

### 1.5 印 `~` `!` `^`（どれも演算子ではない）

| 形 | 意味 |
|---|---|
| `name~(args)` | flow のインスタンス（状態を持つ）を作る呼び出し。組込みの遅延も `prev~(x)` `delay~(x, N)`。全ての枝を評価する `if~` / `match~` と `par~` も同じ印 |
| `recv.name!(args)` | `inout self` のメソッド（受け手を変える）の呼び出し（`buf.push!(x)`）。`!` が無いと E0713 |
| `^name` | flow の本体で、下で定義する `let` を指す帰還の参照。`prev~` / `delay~` / `vdelay~` の第 1 引数の中だけ |

- 印と名前の間、印と `(` の間に空白を空けない（`saw~(f0)`、`^y`）。flow を `~` 無しで呼ぶと E0811、flow でないものに `~` は E0812、flow の外での flow の呼び出しは E0821。
- ビット反転は前置の `!`。二項の `^` は排他的論理和。

### 1.6 演算子の群と混在

二項演算子は群に分かれる（群の中の連鎖の可否）:
- 乗法 `*` `/`、ラップ `*%`、飽和 `*|`（左結合で可）／剰余 `%`（可）／加法 `+` `-`、ラップ `+%` `-%`、飽和 `+|` `-|`（可）
- 比較 `==` `!=` `<` `<=` `>` `>=`（不可）／論理積 `&&`（可）／論理和 `||`（可）
- ビット `&` `|` `^` `<<` `>>`（同じ演算子の連鎖だけ可: `a | b | c`、`x << a << b`）
- 強弱は「乗法 > 加法 > 比較 > 論理積・論理和」と「剰余 > 比較」だけ（`a + b * c`、`i % 2 == 0`、`lo <= x && x < hi` は括弧なしで書く）。強弱の無い群を括弧なしで混ぜると E0010: `w + 1 % N` → `(w + 1) % N`、`a * b % c` → `(a * b) % c`、`x & 1 == 0` → `(x & 1) == 0`、`a & b | c` → `(a & b) | c`、`p && q || r` → `(p && q) || r`、`lo < x < hi` → `lo < x && x < hi`。
- 結合の強さ: 後置（`f(x)` `.f` `[i]` `?` `~(` `!(`）> 前置（`-` `!`）> `as` `at` > 二項 > 範囲。前置の `+` は無い。前置の重ねは括弧（`-(-x)`、E0012）。`a - -b` は書ける。
- `if`・`match`・ブロック `{ … }`・無名関数・`unsafe`・`handle`・`par` を演算子の被演算子にするときは括弧で囲む（`(if c { 1 } else { 2 }) + 10`、E0013）。`let` の右辺や引数には括弧なしで書く。

### 1.7 数の演算・変換・評価順
- `+ - *` の溢れ、`/` `%` の 0 除算、`MIN / -1`、ビット幅以上のシフトは、ビルドの種類によらず panic。符号なしに単項 `-` は無い（E0401。2 の補数の否定は `0 -% u`）。
- ラップは `+%` `-%` `*%`、飽和は `+|` `-|` `*|`（位相は `phase +% inc`、リングの添字は `(w +% 1) % N`）。シフト量は `U32`。`>>` は符号付きで算術、符号なしで論理。
- 数のメソッドは `div_euclid` `rem_euclid`、検査付きの `checked_add` など（`Option` を返す）、`to_bits()` だけ。`abs` `min` `max` `sqrt` `floor` `pow` `is_nan` などは `std.math` の関数（`use std.math.abs` して `abs(x)`）。
- 浮動小数は IEEE 754 のとおりで、FMA への縮約も再結合もしない。浮動小数の `%` は `fmod`。
- `as` は情報を失わない拡大だけ（同じ符号の整数の拡大、符号なし → より広い符号付き、`F32` → `F64`、16 ビット以下の整数 → `F32`、32 ビット以下の整数 → `F64`）。それ以外は変換先の型の関連関数: 整数 → 整数は `I8.narrow_from(n)`（`Option`）、浮動小数 → 整数は `I32.trunc_from(y)`（0 方向、範囲外と NaN は panic）か `I32.trunc_sat_from(y)`（飽和、NaN は 0。rt ではこちら）、それ以外の浮動小数への変換（`F64` → `F32`、`I32` `U32` `I64` `U64` → `F32`、`I64` `U64` → `F64`）は `F32.round_from(x)` / `F64.round_from(x)`（最近接偶数）、ビット表現は `y.to_bits()` と `F32.from_bits(u)`。
- `as` の式を二項演算子の被演算子にするときと `as` を重ねるときは括弧が要る（E0011）。`as` で書ける組に変換関数は書けない（E0413）。
- 評価順は左から右（Rust と同じ）。呼び出しは呼び先・受け手・引数の順、代入は右辺が先、`&&` `||` は短絡、範囲の端は最初に一度だけ評価する。

### 1.8 書かない形 → 書く形

| 書かない形 | 書く形 |
|---|---|
| `/* c */` / `let a = b;` | `// c` / `let a = b` |
| `i32` `f64` `bool` `usize` | `I32` `F64` `Bool` `U32` |
| `1u8` `1.0f32` / `1.` `.5` `0o17` `1'000` | `1` `1.0` / `1.0` `0.5` `15` `1_000`（`017` は読みが割れるので E0020） |
| `2 * x`（`x: F32`） | `2.0 * x` |
| `f"{x}"` `r"\d"` `"""…"""` | `"{x}"` `"\\d"` |
| `"{x + 1}"` `"{f(x)}"` `"{x:.2}"` | `let y = x + 1` の後に `"{y}"`（書式指定は無い） |
| `"\x41"` `"\u0041"` / `"a}b"` | `"\u{41}"` / `"a}}b"` |
| 行頭の `+ b` / `}` の次の行の `else {` | 前の行の末尾に `a +` / `} else {` |
| `f (x)` `a . b` `x ?` `- x` `a -b` | `f(x)` `a.b` `x?` `-x` `a - b` |
| `+x` / `- -x` / `x += 1` `x++` | `x` / `-(-x)` / 文の `x = x + 1`（`--x` は減分と読まれる） |
| `c ? a : b` / `a ** b` / `a === b` / `~x` | `if c { a } else { b }` / `pow(a, b)` / `a == b` / `!x` |
| `x.abs()` / `x.wrapping_add(y)` | `abs(x)`（`std.math`） / `x +% y` |
| `y as I32`（`y: F32`） / `n as I32`（`n: I64`） / `k as F32`（`k: I32`） | `I32.trunc_sat_from(y)` / `I32.narrow_from(n)` / `F32.round_from(k)` |
| `acc + x as F64` / `x as I64 as F64` | `acc + (x as F64)` / `(x as I64) as F64` |
| `myVal` `_x` `a__b` / `fn f(in: I32)` | `my_val` `x` `a_b` / `fn f(in_: I32)` |
| `saw ~(f0)` `^ y` / flow の中の `saw(f0)` / `d.bump()`（`inout self`） | `saw~(f0)` `^y` / `saw~(f0)` / `d.bump!()` |

### 1.9 例

```onsa
use std.math.abs

/// 直後の宣言に付く doc コメント
const MAX_VOICES: U32 = 16

pub fn step(w: U32, x: F32, k: I64) -> (U32, F64, Option[I32]) {
  let s = 2.0 * x -
    abs(x)
  ((w +% 1) % MAX_VOICES, (s as F64) + 0.5, I32.narrow_from(k))
}

pub flow onepole(x: F32 at sample, a: F32 at block) -> F32 at sample {
  let y = x + a * prev~(^y)
  y
}

pub flow cascade(x: F32 at sample) -> F32 at sample {
  onepole~(onepole~(x, 0.5), 0.25)
}
```

## 2. 型・値・関数・trait

### 2.1 組込み型と種
| 型 | 種 | 書き方・注意 |
|---|---|---|
| `I8`〜`I64` `U8`〜`U64` `F32` `F64` `Bool` `Char` `()` | Copy | `usize` は無く、添字・長さ・`len()` は全て `U32` |
| `[T; N]`、`(A, B)`（2 要素以上） | 要素に従う | `[0.0; 4]`、`t.0`。1 要素のタプルは無い |
| `Option[T]`、`Result[T, E]` | 中身に従う | 列挙子は修飾しない: `Some(x)` `None` `Ok(v)` `Err(e)` |
| `Buf[T]`（ヒープ。可変、長さは生成時に固定、`T: Copy`） | Affine | `Buf.zeroed(n)`（`uses {Alloc}`）。複製できず `move` で渡す |
| `Span[T]`（連続した要素のビュー） | — | 引数の型にだけ書く。`[T; N]`・`Buf[T]`・`b.slice(from, to)` を渡せる |
| `Str` `Bytes` `Array[T]` `Map[K, V]` `Set[T]` | Shared | 参照カウント＋書き込み時コピー（この版では未対応: check は通るが test / build で E0200） |
| `fn(A) -> R`、`rt fn(A) -> R`、`fn(inout A)`、`fn(move A) -> R` | Copy | 捕捉の無い関数値。引数のモードは型の一部（2.6） |

- 種は構造で決まる。Copy はビットコピー、Shared は共有、Affine（`Buf`・flow の状態と、それを含む型）はムーブだけ。両方を含む型は Affine。
- `Copy`・`Dup`（Copy か Shared）は trait でなく種の制約で、境界にだけ書く。`impl Copy`・`: Copy` の derive・`.clone()` は無い（代入と受け渡しは常に値のコピー）。空の判定は `len() == 0`（`is_empty` は無い）。

### 2.2 struct・enum・総称
```onsa
use std.array

pub struct Point: PartialEq + Default {
  x: F32,
  y: F32 = 0.0, // フィールドの既定値
}

impl Point {
  pub fn new(x: F32) -> Point {
    Point { x: x, ... } // 書かないフィールドを既定値で埋める
  }
}

pub struct Ring[T, const N: U32] {
  data: [T; N],
  priv head: U32, // モジュールの外から隠す
}

impl[T: Copy, const N: U32] Ring[T, N] {
  pub rt fn push(inout self, v: T) {
    self.data[self.head] = v
    self.head = (self.head + 1) % N
  }
}

pub fn sum_all[T: AnyNum, const N: U32](xs: [T; N]) -> T {
  var acc = T.ZERO // 総称の本体では 0 をリテラルで書けない
  for x in xs {
    acc = acc + x
  }
  acc
}

fn bump(inout x: F32, k: F32) {
  x = x + k
}

fn size(move b: Buf[F32]) -> U32 uses {Alloc} {
  b.len() // 所有する b がここで破棄されるので Alloc が要る
}

pub fn demo(k: F32) -> F32 uses {Alloc} {
  var acc: F32 = 0.0
  bump(inout acc, k) // inout は呼ぶ側にも書く
  let p = Point.new(2.0)
  var r = Ring::[F32, 4] { data: [0.0; 4], head: 0 } // 式の中の型引数は ::[…]
  r.push!(acc)                                       // inout self のメソッドは名前の直後に !
  let w: [F32; 4] = array.from_fn(fn(i) { k * F32.round_from(i) })
  let b = Buf::[F32].zeroed(8)
  let n = size(move b) // Affine は move で渡す。b は以後使えない
  sum_all(w) + p.x + r.data[0] + F32.round_from(n)
}
```
- struct リテラルは全フィールドを `名前: 値` で書く（`P { x }` は無い。過不足は E0410）。末尾の `...`（後ろに `,` を置かない）は既定値で埋める。フィールドは struct の可視性を継ぎ、隠すものにだけ `priv`（`pub` は E0020）。
- enum の列挙子はタプル形か単位形だけ（`pub enum Shape { Circle(F32), Rect(Point), Empty }`）。名前付きフィールドは struct で包む。`Option`・`Result` 以外の列挙子は式でもパターンでも `Shape.Circle(r)` と修飾する。パスの区切りは全て `.`（`::` は無い）。
- タプル struct（newtype）と単位 struct は無い。`type Sample = F32` は別名で、新しい型を作らず、型パラメータを持てず、`impl` の対象に書けない（E0307）。自分を値として含む型は書けない（E0311。`Box` は無い）。
- 型パラメータと型引数は `[ ]`（`fn f[T: Num](x: T)`、`Option[I32]`、`impl[T] W[T]`）。式の中でだけ `名前::[…]`: `clamp::[I32](5, 0, 3)`、`Buf::[F32].zeroed(4)`、`None::[I32]`、総称の enum は `E::[I32].B`。
- const パラメータは `const N: U32` だけ（他の型はこの版では未対応、E0200）。配列の長さは整数リテラルか定数の名前。`[F32; N * 2]`（const パラメータの演算）は E0417。`[F32; K * 2]` と、式で計算した `const`（`const M: U32 = K * 2` の `M`）を長さに使うのは、この版では未対応（E0200）。`M` を値として読むのは書ける。
- 境界は `+` で並べる（`[T: Num + Default]`）。使えるのは演算子 trait（`Add` `Sub` `Mul` `Div` `Rem` `Neg` `PartialEq` `PartialOrd` など）、`Eq` `Ord` `Hash` `Show` `Default` `Ordinal`、`Copy`、数の trait: `AnyNum`（符号なしも含む全ての数。`T.ZERO`）、`Num`（負の数を持つ数）、`Float`（`F32` `F64`。`T.ONE` `T.PI`）、`Int`、`Unsigned`。`Iter` `IntoIter` `Drop` と利用者の trait を境界にするのは、この版では未対応（E0200）。
- 型パラメータには暗黙に `Dup` が付き、Affine（`Buf` など）を渡すと E0416。Affine も受けるなら `[T: ?Dup]` と書き、値は `move` で扱う（複製できない）。
- 総称の本体では整数リテラルは `T` にならず（E0401）、小数リテラルは `T: Float` のときだけ `T` になる。0 は `T.ZERO`、1 は `T.ONE`、既定値は `T.default()`。

### 2.3 推論の範囲
- シグネチャは全て注釈し、推論は関数本体の中だけ。本体は文の順に一方向に進み、後の文で型が決まるのは許す（`var acc = 0.0` の後の `acc = acc + x`）。返り値だけに現れる型パラメータは型引数か注釈で決める（`fn mk[T: Default]() -> T` なら `let v: I32 = mk()`）。
- フィールド・メソッド・`as` の左辺・`match` の対象は、その時点で型が決まっていなければ E0420（`var acc = 0.0` の直後の `acc.abs()` も）。注釈を書く。
- 残った整数リテラルは `I32`。小数リテラルには既定が無く E0405（`let x: F32 = 1.5`）。返り値の型を本体から推論するのは無名関数だけ。

### 2.4 値と変数
- `let` は不変、`var` は可変でローカルだけ（モジュールの変数・`static` は無く、`const NAME: T = 式`）。初期化式は省けない。代入は値の代入（`var b = a` の後で `b` を変えても `a` は変わらない）。参照とライフタイムは無い。
- `const` の初期化式はコンパイル時に一度だけ評価し、結果を読み取り専用の静的領域に置く（C では `static const`。flow の状態には入らない）。効果行が空か `Alloc` だけの関数を呼べるので、表は関数で作って `const SINE: [F32; 1024] = make_sine()` と書く（例は 7.3）。初期化式に直に書いた `array.from_fn(…)` とブロックの `let` は、この版では未対応（`onsa test`・`onsa build` で E0200）なので、関数の本体に移す。
- シャドーイングは無い（E0304）。`let x = x + 1`、内側のスコープの同名、引数・モジュールの項目・`use` した名前・prelude と同名のローカルも誤り。兄弟のスコープでは同名を使える。
- 読まない束縛は E0309 で `_` にする（`let _ = e`、`let (a, _) = t`）。途中の文に `()` でない値を置くと E0418（`let _ = f(x)`）。
- 分解は `let (a, b) = t`、`let Point { x: a, y: _ } = p`。タプルへの代入 `(a, b) = (b, a)` は無い（E0415）。

### 2.5 引数のモードとレシーバ
| モード | 宣言 | 呼び出し | 意味 |
|---|---|---|---|
| 借用（既定） | `x: T` | `f(x)` | 読み取り専用（代入は E0701） |
| `inout` | `inout x: T` | `f(inout x)` | 排他的な可変借用。渡せるのは `var`、`inout`・`move` の引数とそのフィールド・要素 |
| `move` | `move x: T` | Affine は `f(move x)`、Copy・Shared は `f(x)` | 所有を受け取る。渡した Affine の変数は以後使えない（E0704） |

- `inout` と `move` は呼ぶ側にも書く（無ければ E0703）。ただし Copy・Shared の値を `move` の引数・代入・リテラルの要素に置くときは書かない（書くと E0703）。一つの呼び出しで同じ変数を `inout` と他の引数に渡すと E0702。
- Affine の変数は消費する位置で `move` を付ける: `let y = move b`、struct リテラルのフィールド、`Some(move b)`（無ければ E0711）。返り値には付けない。所有する Affine の値を破棄する関数は `uses {Alloc}` が要る（E0601）。
- Affine の値からフィールドを取り出す形（`struct Delay { buf: Buf[F32], pos: U32 }` の `move self` のメソッドで `self.buf` を返す）は、この版では未対応（test / build で E0200）。`let Delay { buf: b, pos: _ } = move self` と分解して書く。
- レシーバは `self`（借用）・`inout self`・`move self`。`inout self` のメソッドは名前の直後に `!` を付けて呼ぶ（`r.push!(x)`、`xs.fill!(0.0)`。無ければ E0713、他に付ければ E0714）。`move self` には印を付けない。

### 2.6 関数・メソッド
- 形は `[pub] [rt] fn 名前[型パラメータ](引数) [-> 返り値] [uses {効果}] { 本体 }`。引数と返り値は必ず注釈し、返り値が `()` のときだけ `->` を省く（`-> ()` は書かない）。本体の値は最後の式で、`return` は途中で抜けるときだけ。
- 多重定義・既定引数・可変長引数・名前付き引数・`where` 節は無い。
- `impl` の関数は `.` でだけ呼ぶ（関連関数 `Point.new(2.0)`、メソッド `p.norm()`。`Point.norm(p)` は E0308）。自由関数は `f(x)` だけ。`impl` の中の `Self` は対象の型（`Self.new(0.0)`）。関連定数は `impl P { const ORIGIN: P = … }` と書き `P.ORIGIN` で読む。メンバの `pub` は型が `pub` のときだけ（他は E0020）。
- 無名関数は `fn(x: F32) -> F32 { x * 2.0 }`（縦棒のクロージャ `|x| x * 2.0` は無い）。期待型の分かる位置では型を省ける（`fn(i) { … }`。モードは省けない）。捕捉はコピーで読み取り専用。
- 関数値は `f.(x)` で呼ぶ（`f(x)` は `fn` で宣言した項目の呼び出し。取り違えは E0020）。既定のモードの関数型の引数は返せず保存できない（E0710）。保存するなら `move f: fn(I32) -> I32`（捕捉の無い関数だけ）。
- この版では、無名関数は `array.from_fn` の引数（名前付き関数も可）としてだけ使え、それ以外の関数値の受け渡し（`twice(soft, x)`）と `f.(x)` の呼び出しは未対応（check は通るが test / build で E0200）。
- 関数に付く属性は `@fp(relaxed)`（FMA と再結合を許す）と `@export`（トップレベルの `pub fn` を C の ABI に出す。引数なし）だけ。`@inline`・`#[…]` は無い（E0005・E0020）。

### 2.7 derive と trait
- derive は型の名前の後、`{` の前に `: trait + trait` で書く（`pub struct Key: PartialEq + Eq + Hash {`）。並べられるのは `PartialEq` `Eq` `PartialOrd` `Ord` `Hash` `Default` `Ordinal` と `Show`（`Show` はこの版では未対応、E0200）。上位の trait は一緒に生成される。
- enum に `Default` は付けられない（E0416）。`Ordinal` は単位形だけの enum に付け、`m.ordinal()` と `Mode.from_ordinal(n)`（`Option` を返す）を得る。
- trait の宣言（`pub trait Tr { … }`）と `impl Tr for Ty` は、この版では未対応（E0200）。例外は `impl Default for Mode { rt fn default() -> Mode { Mode.Off } }` だけ（`Mode.default()`）。トレイトオブジェクトと特殊化は無い。

### 2.8 書かない形 → 書く形
| 書かない形 | 書く形 |
|---|---|
| `fn id<T>(x: T)`、`Option<F32>`、`where T: Copy` | `fn id[T: Copy](x: T)`、`Option[F32]` |
| `id::<U8>(1)`、`id[U8](1)` | `id::[U8](1)` |
| `x: &F32`、`&self` / `x: &mut F32`、`&mut self` | `x: F32`、`self` / `inout x: F32`、`inout self` |
| `xs: &[F32]`、`xs: &mut [F32]` | `xs: Span[F32]`、`inout xs: Span[F32]` |
| `let mut x = 0`、`mut self` | `var x = 0`、`inout self`（変更）か `move self`（所有） |
| `bump(acc)`（`inout` の引数）、`xs.fill(0.0)` | `bump(inout acc)`、`xs.fill!(0.0)` |
| `Shape::Circle(r)`、`Circle(r)`、`Self::new()` | `Shape.Circle(r)`、`Self.new()` |
| `Option::None`、`Option.Some(x)` | `None`、`Some(x)` |
| `P { x, y }` | `P { x: x, y: y }` |
| `struct Hz(F32)`、`struct P;`、`enum E { R { w: F32 } }` | `struct Hz { priv value: F32 }`、`enum E { R(RSize) }` |
| `#[derive(PartialEq)]`、`@derive(…)`、`impl Copy for P {}` | `struct P: PartialEq {`（Copy は書かない） |
| `i32`、`f32`、`usize` | `I32`、`F32`、`U32` |
| `f(x)`（関数値の呼び出し） | `f.(x)` |
| `fn f() -> () {`、末尾の `return x` | `fn f() {`、`x` |
| `static X: I32 = 1`、`const fn f()` | `const X: I32 = 1`、`fn f()` |

## 3. 制御・効果・エラー・rt・メモリ

### 3.1 制御
- `if` と `match` は式。値に使う `if` には `else` が要る。条件に括弧は要らない。
- ループは `for` と `while` だけ。無限ループは `while true`。`break` / `continue` は値もラベルも取らない（外のループを抜けるには、フラグか、関数に分けて `return`）。
- 範囲は `for` の見出しにだけ書く: `0 ..< n`（`n` を含まない）、`0 ..= n`（含む。端が型の最大値でも溢れない）。fmt の形は演算子の両側に空白。端は整数で、始点が終点以上なら空。
- `for x in xs` は借用の反復（配列・`Span`・`Buf`。`xs` は変わらない）。`for x in move xs` は消費し、`x` が要素を所有する。添字が要るときは `for i in 0 ..< xs.len()`。
- `return` / `break` / `continue` は文で、式の位置に置けない。`return` は行末で終わる（値は同じ行に書く）。
- 発散するもの（`return` `break` `continue` `panic(...)`、抜ける `break` の無い `while true`）はどの型の位置にも置ける: `let k = if c { 1 } else { return 0 }`。`while true` で終わる関数に末尾の値は要らない。発散の後の文は E0503。使わない束縛は E0309 なので `_` にする（`for _ in 0 ..< n`、`Some(_) =>`）。

### 3.2 `match` とパターン
- 腕は `パターン => 式,`。網羅的でないと E0501、前の腕に覆われて選ばれない腕は E0503。
- 網羅に数えるのは enum の列挙子・`Bool`・`()` と、それらから成るタプル・struct だけ。整数・`Char`・`Str` のリテラルの腕は、全部並べても最後に `_` か束縛の腕が要る。
- パターン: リテラル（整数・`Char`・`Bool`・`Str`。浮動小数はガードで `x if x == 1.0`）、定数（`LIMIT`、`I32.MAX`。`==` で比べる）、`_`、束縛（小文字で始まる名前）、列挙子（`Mode.Gain(g)`。型で修飾する。`Some` `None` `Ok` `Err` だけは裸）、タプル `(a, 0)`、struct（全フィールドを書く `Pt { x: px, y: _ }`、または最後の `_` で残りを無視する `Pt { x: px, _ }`）、選択 `0 | 1 =>`（先頭の `|`、`||`、`0, 1 =>` は E0020）、ガード `Some(x) if x > 0 =>`。
- `match x` は借用で `x` は変わらない。`match move x` は（所有する）`x` を消費し、腕の束縛が中身を所有する。
- `let` には反駁不能なパターン（タプル・struct・`()`）だけ: `let (a, b) = pair`。列挙子は E0502。
- この版では、値として使う `match` は「一つの enum の列挙子で分けるだけ」の形に限る（`Option` / `Result` を含む。`_` の腕と列挙子の中の `_` は可）。ガード・リテラル・タプル・struct・入れ子・選択の腕を持つ `match` は `check` を通っても `onsa test` / `build` で E0200 になるので、文として書き、各腕で `var` に代入する（下の `sign`）。束縛を持つ選択 `(x, 0) | (0, x)` はどこでも E0200 で、腕を分ける。

```onsa
enum LookupError {
  NotFound,
  TooBig(U32),
}

enum AppError {
  Lookup(LookupError),
}

fn sign(x: I32) -> I32 {
  var r = -1
  match x {
    0 => { r = 0 },
    k if k > 0 => { r = 1 },
    _ => {},
  }
  r
}

fn locate(xs: [U32; 4], v: U32) -> Result[U32, LookupError] {
  if v > 99 {
    return Err(LookupError.TooBig(v))
  }
  for i in 0 ..< 4 {
    if xs[i] == v {
      return Ok(i)
    }
  }
  Err(LookupError.NotFound)
}

fn both(xs: [U32; 4], a: U32, b: U32) -> Result[U32, LookupError] {
  let i = locate(xs, a)?
  let j = locate(xs, b)?
  Ok(i + j)
}

fn total(xs: [U32; 4]) -> Result[U32, AppError] {
  let s = match both(xs, 3, 5) {
    Ok(s) => s,
    Err(e) => { return Err(AppError.Lookup(e)) },
  }
  Ok(s * 2)
}
```

### 3.3 他の言語の癖で書く誤り

| 書かない形 | 書く形 |
|---|---|
| `for i in 0..n`（E0020）、`loop { … }` | `for i in 0 ..< n` / `0 ..= n`、`while true { … }` |
| `let r = 0..<n`、`xs[1..3]`、`(0..n).rev()`、`xs.iter().enumerate()` | 範囲は値でない。部分は `xs.slice(1, 3)`、添字は `for i in 0 ..< xs.len()`、逆順は `while` |
| `if let Some(x) = o`、`while let …`、`let Some(x) = o else { … }` | `match o { Some(x) => …, None => … }` |
| `None => return 0,`（E0020） | `None => { return 0 },` |
| `1..=3 =>`、`n @ 1..<5 =>`、`1.0 =>`（E0020） | `k if 1 <= k && k <= 3 =>`、`n if 1 <= n && n < 5 =>`、`x if x == 1.0 =>` |
| `M::A =>`、`A =>` | `M.A =>` |
| `Pt { x, .. } =>` | `Pt { x: x, _ } =>` |
| `break v`、`'outer: while …` | 無い。`var` に入れて `break`、外まで抜けるなら関数に分けて `return` |
| `assert!(c)`、`assert c, "msg"`（E0020） | `assert c`（文。値は `()`） |
| `panic!("…")`、`panic("x = {x}")`（E0417） | `panic("x is negative")`（補間の無いリテラルだけ） |
| `o.unwrap_or(d)`、`o.is_some()`、`r.ok()`（E0413） | `match` で書く（メソッドは `unwrap` と `map_err` だけ） |
| `?` で別のエラー型へ暗黙に変換（E0414） | `match` で変換して `return Err(…)`（上の `total`） |

### 3.4 エラーと panic
- `Result[T, E]`（`Ok` / `Err`）と `Option[T]`（`Some` / `None`）は prelude にある。後置 `?` は、囲む関数の返り値と同じ種類（`Result` か `Option`）で、`Result` ならエラーの型も同じときだけ使える（E0414）。`From` 相当の暗黙の変換は無い。
- 仕様は変換に `r.map_err(f)` を持つが、この版では関数値と無名関数が未対応で `onsa test` / `build` が E0200 になる。`match` で変換する。
- panic する場合: 整数の溢れ（`+ - *`、`-MIN`）、ゼロ除算、ビット幅以上のシフト、範囲外の添字 `xs[i]` と `xs.slice(from, to)`、`unwrap()` の `None` / `Err`、`assert` の失敗、`panic(msg)`。panic は効果行に出ず、`rt` の中でも起き、巻き戻さない（破棄も `Drop` も起きない）。
- 溢れを意図するときは明示する: ラップ `a +% b`（`-%` `*%`）、飽和 `a +| b`（`-|` `*|`）、検査付き `a.checked_add(b)`（`Option`）。範囲外を許す読みは `xs.get(i)`（`Option`）。
- `panic("…")` は起こらないはずの分岐に使う（`_ => panic("unreachable")`）。ホストから来る値など実際に来うる範囲外は、panic せず既定値にする。

### 3.5 効果
- 効果行は返り値の後に書く: `fn render(n: U32) -> Buf[F32] uses {Alloc} { … }`。空なら書かない（純粋関数）。本体で使う効果は全て効果行に要る（E0601）。順は無関係で、重複は E0602。
- 標準の効果: `Fs` `Stdout` `Stdin`（blocking）、`Clock` `Random` `Log`（rt 効果）、`Alloc` `Block`（prelude）。`use std.fs.Fs` のように取り込む。`test` の本体ではランナーが `Alloc` を与える。この版では効果行に書けるのは `Alloc` だけ（他は E0200。std の他の効果は操作も持たない）。`effect` / `blocking effect` / `handler` の宣言、`handle { … } with h`、効果行変数も E0200 なので書かない（`std.mem.arena` も無い）。

### 3.6 `rt` とメモリ
- 記憶域: Copy 値・固定長配列・struct・flow の状態は値として置かれ、ヒープを使わない。ヒープを使うのは `Buf[T]`（`Buf.zeroed(n)`）と Shared の値（`Str` など）だけ。バッファは `rt` でない側で `Buf` を確保し、`rt` の関数には `inout out: Span[F32]` で渡す（`Buf` は `Span` の引数にそのまま渡せる。下の例）。
- `Alloc` が要る操作: 補間文字列・`Buf`・Shared の値を作ること、所有するそれら（を含む値）を破棄すること（`move b: Buf[F32]` の引数を返さずに終える、`var` や `inout` の `Buf` を上書きする）。借用して読み書きするだけ、返り値や `move` で移すだけなら要らない。
- `rt fn`（実時間の文脈で呼べる関数）の規則: 効果行に `Alloc` と blocking の効果を書けない（E0902、E0904）。本体で暗黙の `Alloc`（補間、`Buf.zeroed`、所有する `Buf` の破棄）を使うと E0601。`rt` でない関数の呼び出しは E0901（`map_err` も `rt` でない）、再帰は E0903。ループの回数は検査しない。使えるもの: `panic`、`assert`、`unwrap`、`std.math` の関数、数の変換と検査付きの演算、配列と `Span` の `len` `get` `slice` `fill!` `copy_from!`。
- `@mem(bulk) let line = delay~(x, N)`（flow の長い遅延線を外部 RAM へ置く印）はこの版では E0200。`@mem(fast)` は書かない（E0020）。Shared の型（`Str` など）の値は `onsa test` / `build` で E0200（`panic` の引数のリテラルは可）。`Buf` はインタプリタ（`onsa test`）では使えるが、C へのビルドで E0200。

```onsa
use std.math.abs

rt fn shape(inout out: Span[F32], drive: F32) {
  for i in 0 ..< out.len() {
    let x = out[i] * drive
    out[i] = x / (1.0 + abs(x))
  }
}

fn render(n: U32) -> Buf[F32] uses {Alloc} {
  var b: Buf[F32] = Buf.zeroed(n)
  b.fill!(1.0)
  shape(inout b, 2.0)
  b
}
```

### 3.7 `main` と実行文脈
- 仕様では `pub fn main() -> Result[(), E] uses {…}` が `kind = "exe"` のターゲットの入口で、ターゲットが効果行の各効果を与える。Onsa はスレッドを作らず、オーディオと制御の文脈はターゲットの登録関数（`device.run`）が与え、文脈の間は `std.sync`（`Swap` `Spsc` `Atomic`。要素は Copy）で受け渡す。panic は `main` ならメッセージを出して終了、export された flow ならその呼び出しの出力を 0 にしてインスタンスを poisoned にする。
- この版では `kind = "exe"` は E0200、`std.sync` と `std.audio` は無い（E0302）。動かせる入口は `test` と、`@export` の flow・関数（`kind = "staticlib"` / `"source"`）だけ。fn の本体の `par i in a ..< b { e }` も E0821 で、`array.from_fn` を使う。
- Vim プラグイン（onsa-vim）の `:Onsa run` は、`main` を一時的なテストから呼んでインタプリタで実行する。そのため `main` はルート直下のファイル（ふつうは `main.onsa`）に `pub fn main()` か `pub fn main() -> Result[(), E]` で置き、効果行は空か `Alloc` だけにする。結果は正常終了か panic（と `Err`）の内容だけ。
- 同じく `:Onsa render [--in noise|impulse|chirp|sine:<Hz>|<音声ファイル>] [--ab] <式>` は、`<式>`（`F32 at sample` の値）を本体にした flow を C にビルドして WAV にし、鳴らす（`--ab` は原音 → 処理後）。式の中の `input` は入力の信号、`sweep` は 0 から 1 へ時間で変わる `block` の値（例: `lp~(input, 0.5 + (0.49 * sweep))`）。式に書けるのは、今のモジュールの最上位の flow・fn・const とリテラルだけ。パッケージのどこかに `Str` の値か関数値があると失敗するので、鳴らしたい flow のパッケージには書かない。音を聞かせる flow は、モノラルの `F32 at sample` を出す形にする。

## 4. flow（信号処理）

flow は同期データフローの信号処理ノード。本体は 1 サンプルごとに評価する式で、状態は遅延とインスタンスにだけある。FAUST と違い、全ての信号に `let` で名前を付ける。

### 宣言と本体

```onsa
use std.math.{cos, exp}

@export
pub flow resonator(
  x: F32 at sample,
  @param(min: 20.0, max: 20000.0, default: 500.0, unit: "Hz", scale: "log")
  fc: F32 at block,
  @param(min: 1.0, max: 1000.0, default: 100.0, unit: "Hz")
  bw: F32 at block,
) -> F32 at sample {
  let r = exp(-(F32.PI * bw) / sample_rate()) // block の値: process の呼び出しごとに 1 回
  let w = 2.0 * F32.PI * fc / sample_rate()
  let y1 = prev~(^y) // ^y は下で定義する y（帰還）
  let y2 = prev~(y1)
  let y = (1.0 - r) * x + 2.0 * r * cos(w) * y1 - r * r * y2
  y
}
```

- 入力は `名前: 型 at クロック`、出力は `-> 型 at クロック`。`at` は全ての入出力に必須（E0810）。入力は読むだけ（`inout` / `move` は E0806）。
- 出力のクロックは `sample`（イベントを出す flow は `event` で、本体の値は `Option[E]`）。`block` の出力は無い（E0810）。複数の出力は struct か配列にする（`-> Stereo at sample`、`-> [F32; 2] at sample`）。信号の値型は Copy（`Str`・`Buf` は E0810）。
- 本体は、直下の `let` の並びと最後の式（出力）。`if` の枝や `par` の本体のブロックは式一つで、中の `let` は E0806（分けたいなら flow に分ける）。書けない（E0806）: `var`・代入・`for`・`while`・`return`・`?`・`assert`・`!` の呼び出し・クロージャ・関数値。ループは `par~` / `par`、変わる状態は `prev~(^名前)` で書く。
- 名前は上から順に定義し、シャドーイングは無い（E0304）。下の `let` は、遅延の第 1 引数の中で `^名前` としてだけ読める（E0801）。`prev` `delay` `vdelay` `sample_rate` `sample_tick` は組込み名で、入力や `let` の名前にできない。

### クロックと `at`

| クロック | 値が変わる時 | 生成 API で渡す所 |
|---|---|---|
| `init` | `init` で 1 回 | `Config` |
| `block` | `process` の呼び出しごとに 1 回 | `Params` |
| `event` | その入力のイベントごと | イベントの列 |
| `sample` | サンプルごと | `Span` |

- 順序は `定数 < init < block < event < sample`（定数は `const` とリテラル）。遅い値は速い式でそのまま読める（`x * gain`）。速い値を遅い所（`block` の入力など）へ渡すと E0815。
- 式のクロックは被演算子の最大。`init`・`block` だけで決まる部分式はコンパイラがその段へ巻き上げるので、係数の計算を手でループの外に出さなくてよい。`e at k` は昇格の印（値も状態も変えない）。`at` は値の式の後ろに書き、束縛の側（`let y at sample = …`）には書かない（E0020）。
- 巻き上げは一つの本体の中だけで、利用者の flow の入力のクロックは宣言で決まる。`at sample` の入力に `block` の値を渡しても、その flow の中では毎サンプルの式になる。係数の重い計算（`exp`・`cos`）を `block` で済ませたいなら、計算を `rt fn` にして呼ぶ側の本体で呼び、状態を持つ flow には係数を渡す（`let (a, b, c) = coef(f, bw, sample_rate())` の後 `biquad~(x, a, b, c)`。`f`・`bw` が `block` なら `coef` は `block` の段で 1 回）。
- 呼べる fn: `rt fn` は点ごとに呼べる。`rt` でない fn は引数が全て `init` 以下のときだけ（E0815）。効果を持つ fn（`Alloc` も）は呼べない（E0805）。
- `sample_rate()` はインスタンスのサンプルレート（`F32`、`init`）、`sample_tick()` は `reset` からの刻み数（`U32`）。テンポなどホストの情報は `block` の入力で受ける。

### 遅延と帰還

| 形 | 意味 |
|---|---|
| `prev~(e)`、`prev~(e, init)` | 1 刻み前。最初は `init`（省くと `T.default()`。0 以外のときだけ書く） |
| `delay~(e, N)`、`delay~(e, N, init)` | N 刻み前（`N >= 2`。1 は `prev~` と書く、E0807） |
| `vdelay~(e, d, MAX)`、`vdelay~(e, d, MAX, init)` | 可変長、線形補間。`T` は浮動小数、`d` は `[1, MAX]` に飽和 |

- `N`・`MAX` は整数リテラルか、値が整数リテラルの `const`。式（`N * 2`）は（この版では未対応、E0200）。秒で決める長さは `d = time * sample_rate()` を `vdelay~` に渡す。
- `init` 引数は `init` 以下のクロック（`block` は E0815）。第 1 引数は `sample`（か `event`）の値で、`block` の値は `prev~(p at sample)` と昇格する（E0813）。
- `^名前` は遅延の第 1 引数の中にだけ書け、利用者の flow の引数には渡せない。インスタンスを通る帰還は `lp~(prev~(^y), p)` と、閉路を切る `prev~` を引数の側に置く。

### 呼び出し・分岐・複製

- `name~(…)` は呼び出し位置ごとに独立した状態を持つインスタンスを作る（同じ flow を 2 か所に書けば状態も 2 つ）。`~` の無い `f(x)` は fn の呼び出し。自分自身を（間接にも）インスタンスにすると E0817。
- flow は値ではない。flow の外（fn・`test`・`const`）に `f~(…)`・`at`・`^`・`if~` を書くと E0821、`sample_rate()` は E0302。外からは名前空間の関数（`lp.process(…)`）で使う。
- `if` / `match` は取る枝だけを評価する。枝に状態を持つもの（インスタンス・遅延・`par~`・修飾子付きの呼び出し）は E0811（`if` の条件と `match` の対象には書ける）。`&&` / `||` の右辺も同じく E0806。値を作る `match` は enum の列挙子（`Some(g)` など）の単純な振り分けにする（リテラル・ガード・入れ子のパターンは `onsa check` を通っても `onsa test` で（この版では未対応、E0200））。
- `if~` / `match~` は全ての枝を評価して（全ての状態を進めて）から選ぶ。`else` は必須。`~` は連鎖の最初の `if` にだけ書く（`else if~` は E0020）。枝に状態が無ければ `~` を書かない（E0812）。
- `par~ i in 0 ..< N { e }` は状態を持つ `e` を N 個並べた構造（反復ではない）で、値は `[T; N]`。状態の無い複製は `par`（取り違えは E0811 / E0812）。`i` は `U32` の `init` の値で定数ではない。範囲の端はリテラルか `const`。

### 修飾子

- `f~(…).when~(c)`: `c`（`Bool`）が真の刻みだけ動き、偽の間は止まって最後の出力を保つ（一度も動いていなければ `T.default()`）。選ばれた時だけ進めるには、`when~` で取ってから普通の `if` で選ぶ。
- `f~(…).reset_if~(r)`: `r` が真の刻みに、その刻みの前で状態を初期値に戻す。水準で読むので、立ち上がりは `gate && !pg`（`let pg = prev~(gate)`）で作る。
- 連鎖は左の全体を包み、順で意味が変わる（`x.when~(c).reset_if~(r)` は止まっている間も戻す、`x.reset_if~(r).when~(c)` は動く刻みにだけ戻す）。受け手は呼び出しそのもの（`let` の名前に付けると E0812）。`.when(c)` は E0811。
- `.down~(N)` / `.up~(N)`（N は 2 以上の 2 のべき乗）は受け手を 1/N・N 倍のレートで動かす。`.down~(N)` の出力は `sample / N` の値で、`sample` の式では `… at sample` と読む（無ければ E0815）。

### 属性

- `@param(…)` は `block` の入力の直前に書く。キーは `min max default step unit scale label id` で `default` は必須（E0809）。入力の型は `F32 F64 I8 I16 I32 U8 U16 U32 Bool`。値は入力と同じ型のリテラル（`F32` に `0` は E0401）。`const` の名前や式は（この版では未対応、E0200）。
- `@param` は宣言だけで、値を飽和させず、Onsa のコードからは読めない。範囲を守るなら本体に `min(max(fb, 0.0), 0.95)`（`std.math`）と書く（`block` の段で 1 回）。
- `@export` は最上位の flow を C に出す。`block` の入力の全てに `@param` が要る（E0809。`init` の入力には要らない）。`event` の入出力を持つ flow の `@export` は（この版では未対応、E0200）。仕様の `@host(…)`・`@latency(…)` はこの版に無く（E0005）、`let` の `@mem(bulk)` は（この版では未対応、E0200）。

### 生成される API と状態の名前

| `flow voice(…)` が同じモジュールに作る項目 | 内容 |
|---|---|
| `voice.State`、`voice.Config`、`voice.Params` | 状態（Affine、固定サイズ、ヒープ無し）、`init` / `block` の入力をフィールドに持つ struct（その入力が無ければ型も `cfg` / `params` 引数も無い） |
| `voice.In` / `voice.Out` | `sample` の入力が 2 つ以上 / 出力が struct のとき。フィールドは `Span` |
| `voice.init(cfg, sample_rate) -> voice.State`、`voice.reset(inout s)` | 状態を作る / 初期値に戻す（`init` の値は保つ） |
| `voice.process(inout s, params, input, inout output)` | `rt`。`input` は `Span[T]` か `voice.In`。入出力が同じ形なら `process_inplace` も |
| `voice.render(cfg, params, input, sample_rate)` | `uses {Alloc}`。`sample` の入力が無い flow は `input` の代わりに `frames: U32`。結果の `o.out`（struct の出力は `o.l` など）は `Buf` |

`onsa interface <file>` は状態のフィールドを出す。名前は `let` の名前（`let src = saw~(f0)` は `src`、`let d = delay~(x, 4)` は `d.buf`・`d.w`）、式の中のノードは `<let>.<種類>_<番号>`（`let a = prev~(lp~(x, 0.3))` は `a.prev_0`・`a.lp_0`）、出力の式の中は `_out.lp_0`、巻き上げは `y._hoist_0`。`_` で始まる欄は処理系が置く。

### テストと例

- flow は `test` の中で `~` で呼べない（E0821）。生成された `render`（全体を 1 回の `process` として処理し、`block` の入力は一定）か、`init` と `process` の繰り返しで動かす。
- 補助は `std.dsp.test` の `impulse(n)`、`energy(xs, from, to) -> F64`、`magnitude_at(xs, freq, sample_rate)`、`assert_near(a: F64, b: F64, tol: F64)`。`event` の入出力を持つ flow の `render` / `process` は（この版では未対応、E0200）で、`sample` の入出力の flow で包んで試す。
- `sample` の入力に一定の値を渡すだけなら、`Buf` を作って埋めずに、定数を入れた包みの flow を `render` する（`flow res_fixed(x: F32 at sample) -> F32 at sample { res~(x, 500.0, 100.0) }`）。
- 次の例の `demo` は、本体の書き方（遅延・帰還・分岐・修飾子・複製）の一覧を兼ねる。

```onsa
use std.dsp.test.{impulse, assert_near}

pub flow lp(x: F32 at sample, p: F32 at block) -> F32 at sample {
  let y = (1.0 - p) * x + p * prev~(^y)
  y
}

pub flow demo(x: F32 at sample, on: Bool at block, wet: Option[F32] at block, gate: Bool at sample) -> F32 at sample {
  let env = prev~(^env * 0.999, 1.0)                                // 初期値 1.0 の帰還
  let fb = x + 0.5 * lp~(prev~(^fb), 0.3)                           // インスタンスを通る帰還
  let echo = vdelay~(fb + 0.5 * ^echo, 0.25 * sample_rate(), 96000) // 長さは定数、d は秒から
  let a = if~ on { lp~(x, 0.3) } else { x }                         // 両方の枝の状態を毎サンプル進める
  let held = lp~(x, 0.3).when~(on)                                  // on の間だけ進める
  let b = if on { held } else { 0.0 }
  let pg = prev~(gate)
  let c = lp~(x, 0.9).reset_if~(gate && !pg) // gate の立ち上がりで初期化
  let m = match~ wet {
    Some(g) => g * lp~(x, 0.5),
    None => x,
  }
  let v = par~ i in 0 ..< 4 { lp~(x, 0.1 * F32.round_from(i)) }
  echo * env + delay~(x, 64) + a + b + c + m + v[0] + v[3]
}

test "lp impulse response" {
  let o = lp.render(lp.Params { p: 0.5 }, impulse(4), 48000.0)
  assert_near(o.out[1] as F64, 0.25, 1.0e-9)
}

test "params per block" {
  var st = lp.init(48000.0)
  var out: Buf[F32] = Buf.zeroed(2)
  lp.process(inout st, lp.Params { p: 0.5 }, impulse(2), inout out)
  assert out[0] == 0.5
}
```

### 書かない形 → 書く形

```text
lp(x, 0.3)                                // E0811 → lp~(x, 0.3)
let y = x + 0.5 * y                       // E0801: 遅延の無い閉路 → x + 0.5 * prev~(^y)
let y = x + 0.5 * ^y                      // E0801: ^ は遅延ではない → prev~(^y)
let y = x + prev~(lp~(^y, 0.3))           // E0801 → x + lp~(prev~(^y), 0.3)
let z = prev~(^x)                         // E0020: x は見えている → prev~(x)
let q = prev~(p)                          // E0813: p は block → prev~(p at sample)
lp~(x, x)                                 // E0815: block の入力に sample の値
let y = if on { lp~(x, 0.3) } else { x }  // E0811 → if~ on { … } else { … }
let g = on && prev~(x) > 0.0              // E0806 → let px = prev~(x) を前に出し on && px > 0.0
let v = par i in 0 ..< 4 { lp~(x, 0.3) }  // E0811 → par~
let s = lp~(x, 0.3)  …  s.when~(c)        // E0812 → lp~(x, 0.3).when~(c)
fn g(x: F32) -> F32 { lp~(x, 0.3) }       // E0821: flow の外 → g を flow にするか lp.process
```

## 5. モジュール・パッケージ・マニフェスト

### モジュールとパッケージ
- 1 ファイル = 1 モジュール。`mod` 宣言は無い。`onsa.toml` のあるディレクトリがパッケージのルートで、その下の `.onsa` を全て集める。モジュールの経路はルートからのファイル経路を `.` でつないだもの（`dsp/gain.onsa` は `dsp.gain`。`dsp.onsa` と `dsp/` は親と子として並べてよい）。`onsa.toml` の無い単一のファイルは、ファイル名を名前にした 1 モジュールのパッケージになる。
- ファイル・ディレクトリ・パッケージの名前は `snake_case`（違反は E0320）。ルート直下の `target/` と `.` で始まる名前は集めない。ルート直下の `tests/` に `.onsa` を置くと E0200（この版では未対応）。ルート直下に `std.onsa` や `std/` を置かない（E0304）。モジュールの循環 import は E0310。

### `use`
- 他のモジュールの名前は `use` で取り込んだときだけ書ける。`use` 無しで見えるのは、自分のモジュールの項目、prelude（`Option` `Result` `Some` `None` `Ok` `Err` `panic` `Alloc` `Block` と演算子・標準の trait）、組込み型だけ（prelude の名前を `use` すると E0304）。
- 経路は常に絶対で、頭は `std` か自分のパッケージのルート直下のモジュール。`use std.math` なら `math.sqrt(x)`、`use std.math.sqrt` なら `sqrt(x)` と書く。並び `use std.math.{sin, cos}` の要素は名前だけ。
- 型の中の名前（列挙子、関連関数、関連定数）と効果の操作は取り込めない。型を取り込んで `Mode.Lin`、`F32.PI` と書く。`use` はトップレベルにだけ書き、可視性を付けない（`priv use` は E0020、`pub use` は E0200（この版では未対応））。同じ名前を二度取り込むと E0304。

| 書かない形 | 書く形 |
|---|---|
| `mod dsp;` | 書かない（ファイルを置くだけ） |
| `use dsp::gain::Gain;` | `use dsp.gain.Gain` |
| `use std.math.*` | `use std.math.{sin, cos}` |
| `use std.math.{sqrt as s}`、`use std.{math.{sin}}` | `use std.math.sqrt`、`use std.math.sin` |
| `std.math.sqrt(x)`（`use` 無し） | `use std.math` と `math.sqrt(x)` |
| `use crate.dsp`、`use super.x`、`use fx.dsp`（自分のパッケージ名） | `use dsp` |
| `main.onsa` の中の `use main`、`main.f()` | `f()`（自分の項目は名前だけで書く） |
| `use dsp.gain.Mode.Lin` | `use dsp.gain.Mode` と `Mode.Lin` |

### 可視性
- `pub` はパッケージの外まで、無指定はパッケージの中、`priv` はモジュールの中に届く。パッケージの中で使うだけなら無指定でよい。`pub(crate)`・`pub(pkg)`・`pub(super)` などは無い（E0020 / E0002）。
- フィールドは struct の可視性を継ぎ、狭めるときだけ `priv` を付ける（フィールドの `pub` は E0020）。固有の `impl` では可視性をブロックでなく各メンバに書き、型より広い `pub` は E0020。列挙子と trait の実装のメンバには書かない。`pub` の宣言の見出し（引数・返り値・フィールドの型など）に `pub` でない型を書くと E0303。

### 例: パッケージ `fx`
`fx/onsa.toml`:
<!-- check: fx/onsa.toml -->
```toml
[package]
name = "fx"
edition = "2026"

[export]
prefix = "fx_"

[targets.host]
kind = "staticlib"
platform = "host"
```
`fx/dsp/gain.onsa`（モジュール `dsp.gain`。`db_to_lin` は無指定なのでパッケージの中から使える）:
<!-- check: fx/dsp/gain.onsa -->
```onsa
use std.math.pow

rt fn db_to_lin(db: F32) -> F32 {
  pow(10.0, db / 20.0)
}
```
`fx/main.onsa`（モジュール `main`。上の二つと一緒に `onsa check fx` で通る）:
<!-- check: fx/main.onsa -->
```onsa
use dsp.gain.db_to_lin
use std.math

@export
pub rt fn amp(x: F32, db: F32) -> F32 {
  math.min(x * db_to_lin(db), 1.0)
}
```

### マニフェスト `onsa.toml`
表とキーは次で全て（他は E1102）。「未対応」と書いた値はこの版では未対応で、そのターゲットの `onsa build` で E0200 になる（`check` は通る）。

| キー | この版で書ける値 |
|---|---|
| `[package]` `name`・`edition` | どちらも必須。`snake_case`（`std` 不可）・`"2026"` だけ |
| `[dependencies]` | `std` は暗黙の依存（書くなら `std = "0.1.0"`）。std 以外の依存は全てのコマンドで E0200（未対応） |
| `[export]` `prefix` | `@export` があるビルドで必須。小文字・数字・`_` からなり、英字で始まり `_` で終わる（`__` と `onsa_` 始まりは不可）。C の名前は `prefix` + 名前の最後の要素 |
| `[targets.<名前>]` `kind` | 必須。`"staticlib"`（ホストだけ）、`"source"`。`exe`・`clap`・`vst3`・`au`・`wasm-worklet` は未対応 |
| `platform` | `"host"` かトリプル。`staticlib` と `lang = "c"` の `source` で必須。クロス（`thumbv7em-none-eabihf` など）は `kind = "source"`・`lang = "c"` で出す（クロスの `staticlib` は未対応） |
| `lang` | `kind = "source"` で必須。`"c"` だけ（`"js"` は未対応） |
| `fp` | `"strict"`（既定）。`"strict-ftz"` は未対応。`"relaxed"` は書けない（E1103） |
| `provides` | 既定は `[]`（ヒープ無し）。書けるのは `["Alloc"]` だけで、他の効果は未対応 |
| `panic`・`panic_messages` | `"poison"`・`"trap"`・`"reset"`・`"halt"`・真偽値 |
| `main_frame`、`[targets.<名前>.memory]`、`[targets.<名前>.bind]` | 既定（`main_frame = "stack"`、`bulk = false`）以外は未対応。`[[plugin]]` はプラグインの `kind` が未対応なので使えない |

### `@fp`・移植可能な核・`target`・FFI
- `@fp(relaxed)` を fn か flow に付けると、その呼び出しの中（呼び先を含む）で FMA への縮約と再結合を許す。値は `relaxed` だけ（`@fp(strict)` は E0005）。既定の `strict` では、IEEE の演算（四則、`sqrt`、`%`、`floor` などの丸め、`abs`・`min`・`max`、比較、変換）は全ての変換先でビット一致し、超越関数（`exp`・`sin`・`pow` など）は 2 ULP 以内での一致に留まる。
- 移植可能な核は、flow、そこから呼ぶ効果行が空の `rt fn`、Copy の struct・enum・固定長配列。DSP の処理は核の中に書く（`uses`・ヒープ・再帰・関数値を使わない）と、全ての変換先に出せる。
- ソースに `cfg` や `#if` は無い。ターゲットごとの実装は `target` 宣言と `bind` で割り当てる仕組みだが、std の外の `target` 宣言と `bind` は E0200（この版では未対応）。`extern "C"`・`unsafe`・`Ptr` も E0200（この版では未対応）。
- `@export` はトップレベルの `pub` の fn と flow に付ける（`pub` でなければ E0303。名前の末尾の `_` は E0320）。export の fn の引数と返り値はスカラとスカラの `Span` だけ（他はビルドで E0200）、効果行は `provides` の中だけ（E0610）。名前の最後の要素が同じ export を二つ置かない。

## 6. テスト・診断・ツール

### 6.1 テスト

- `test "名前" { … }` をモジュールのトップレベルに、テストする項目と同じファイルに書く（`priv` の項目も呼べる）。`pub`・属性・doc コメントは付けない。ルート直下の `tests/` のファイルは E0200。名前は空でない文字列リテラル（補間・改行・タブ・制御文字なし）で、同じモジュールで重複すると E0306。
- `assert 式` は文で、式は `Bool`。偽ならテストが失敗する。`assert!(e)` と文面付きの `assert e, "m"` は E0020。`panic("リテラル")` や添字の範囲外なども失敗になる。
- この版のテストには値を表示する手段が無い（`Stdout`・`Log` に操作が無く、文字列の補間も E0200）。比較の `assert` は、失敗すると両辺の値を出す（下の出力の例）。
- 本体ではテストランナーが `Alloc`（`Buf`・`Str` を作れる）と `Random`（この版では操作が無い）を与える。`handle … with` は E0200 なので、効果を偽物に替えるテストは書けない。
- `std.dsp.test`: `impulse(n) -> Buf[F32]`、`energy(xs, from, to) -> F64`（`[from, to)` の二乗和）、`magnitude_at(xs, freq, sample_rate) -> F32`、`assert_near(a: F64, b: F64, tol: F64)`（浮動小数の近さはこれで確かめる）。flow は生成される `<flow>.render(…)` で一括処理し、`o.out: Buf[F32]` を調べる（引数の形は `onsa interface` で見る）。
- `std.test.check`（性質の検査）は関数値を受けるので、この版の `onsa test` では E0200。使わない。インタプリタの呼び出しの深さの上限は 128。

```onsa
use std.dsp.test.{assert_near, energy, impulse}
use std.math.floor

pub fn wrap01(x: F32) -> F32 {
  x - floor(x)
}
pub flow smooth(x: F32 at sample, k: F32 at block) -> F32 at sample {
  let y = (1.0 - k) * x + k * prev~(^y)
  y
}
test "wrap01 keeps the fraction" {
  assert wrap01(2.25) == 0.25
  assert_near(wrap01(-0.75) as F64, 0.25, 1.0e-6)
}
test "smooth decays" {
  let o = smooth.render(smooth.Params { k: 0.5 }, impulse(256), 48000.0)
  assert o.out[0] == 0.5
  assert energy(o.out, 200, 256) < 1.0e-12
}
```

- 完全な名前は `<モジュールの経路> "<名前>"`（単一ファイルのパッケージではモジュールの経路はファイル名。上を `filters.onsa` に置けば `filters "smooth decays"`）。名前の `\` `"` `{` `}` は `\\` `\"` `{{` `}}` の形で入る。`--filter <text>` は完全な名前に `<text>` を含むテストだけを走らせる（大文字・小文字を区別、一つだけ）。どれにも当たらなければ終了コード 2。
- `onsa test filters.onsa` の結果の例（12 行目を `assert wrap01(3.0) == 1.0` に変えて失敗させた。比較の `assert` は両辺の値も出る）:

```text
test filters "smooth decays" ok
test filters "wrap01 keeps the fraction" failed at filters.onsa:12: assert wrap01(3.0) == 1.0
    left: 0.0
    right: 1.0
1 passed, 1 failed
```

### 6.2 修復ループ

`onsa check --json <経路>` → 各診断の `fixes` から候補を一つ選び、その `edits` を全て当てる（候補が複数あるのは直し方が一つに決まらないときだけ。意図に合う方を選ぶ。候補が無ければ `message`・`notes` と `onsa explain <コード>` を読んで直す）→ 検査し直す。診断が 0 になったら `onsa fmt <ファイル>` → `onsa test --json`。

- 全ての診断はエラーで、警告は無い。使われない束縛も E0309（`_` に束縛する）。一つの宣言（fn・flow・test・impl の各メソッドなど）の中では最初の誤り一つしか報告されない（段の順: 構文 → 名前 → 型 → flow → 引数のモードと移動 → rt と効果 → 使われない束縛）。直すと同じ宣言の次の誤りが出るので、必ず検査し直す。宣言どうしの誤りは一度に全て出る。
- `check` が通っても、`test`・`build`・`interface` の降下で E0200（関数値など）や総称の具体化の誤りが出ることがある。`onsa test` が通るまでを一回りとする。E0200 は「この版のコンパイラが未対応」。別の書き方に変える（代わりの形は note にある）。一覧は `onsa explain E0200`。
- 型付きホール: 式の位置に `_` を書いて検査すると、E0421 が期待される型と候補の名前を示す（``hole of type `F32`; candidates: x``）。

例: `prev~(^y)` の `~` を落とした `smooth.onsa`（実際の出力の空白を詰めた）。

```json
{"diagnostics": [{"code": "E0811", "message": "`prev` is a built-in delay; it holds state and is written `prev~(…)` (§2.6, §11.4)",
  "span": {"file": "smooth.onsa", "line": 2, "col": 31, "end_line": 2, "end_col": 39}, "found": "prev(^y)",
  "fixes": [{"title": "add `~`", "edits": [{"span": {"file": "smooth.onsa", "line": 2, "col": 35, "end_line": 2, "end_col": 35}, "replace": "~"}]}], "notes": []}]}
```

- `span` は行・列とも 1 から数え、`end_col` の文字を含まない。列は文字（Unicode のスカラー値）で数える。挿入は空の範囲の置き換え。一つの候補の編集は重ならないので、後ろの編集から当てると位置がずれない。`file` はパッケージのルートからの経路。`found` は無いことがある。`fixes`・`notes` は空でも出る（note は `message` と、あれば `span`）。知らない欄は読み飛ばす。テキストの出力の 1 行目は `<ファイル>:<行>:<列>: error[<コード>]: <文面>`。
- `onsa test --json` は同じオブジェクトに `tests` を足す。要素は `module`・`name`・`status`（`"ok"` / `"failed"`）と、失敗なら `failure`: `kind`（`"assert"` か `"panic"`）、`message`、`span`、`calls`（失敗した位置から本体までの呼び出しの位置。本体で失敗すれば空）、比較の `assert` なら `left`・`right`。検査の誤りで走らなかったときは `tests` が空。

| 終了コード | 意味（全てのコマンドで共通） |
|---|---|
| 0 | 成功 |
| 1 | 問題が見つかった（診断、`fmt --check` の未整形、テストの失敗） |
| 2 | 働けなかった（使い方・入出力の誤り、当たらない `--filter`、`onsa.toml` の誤り、`fmt` の入力の構文の誤り） |
| 101 | コンパイラの内部エラー。コードを直しに行かず、止まって報告する |

- JSON が出るのは 0・1 と、`onsa.toml` の診断による 2 のときだけ。他の 2 と 101 では標準出力は空で、理由は標準エラーに出る。`onsa.toml` の誤りはソースの編集では直らない。

### 6.3 コマンド（onsa 0.1.0）

| コマンド | 用途 |
|---|---|
| `onsa check [--json] [<経路>]` | 検査 |
| `onsa fmt [--check] <ファイル>…` | 正規形に書き換える。`--check` は書かず、未整形なら 1。構文の誤りがあれば書き換えず 2 |
| `onsa test [--json] [--filter <text>] [<経路>]` | テストをインタプリタで走らせる |
| `onsa interface [--json] [<経路>]` | 公開の署名、flow の生成する API（`render`・`Params`・`State` と大きさ） |
| `onsa explain <コード>` / `onsa graph [--svg] <flow> [<経路>]` | 診断の説明と修正例 / flow の信号グラフ（DOT） |
| `onsa build --target <名前> [<経路>]` / `onsa diff --ast <旧> <新>` | マニフェストのターゲットのビルド / 構造の差分 |

- `<経路>` は一つだけ: `.onsa` ファイル（`onsa.toml` の外なら単一ファイルのパッケージ）、パッケージのディレクトリ、`onsa.toml`。省くと作業ディレクトリから上へ `onsa.toml` を探す。
- この版に無い: `audit`・`play`・`probe`・`primer`・`lsp`、`test` の `--backends`・`--flows`・`--target`・`--seed`、`interface --target`。`build` の `kind` は `staticlib`（ホスト向け）と `source`（`lang = "c"`）だけで、`exe`・`clap`・`vst3`・`au`・`wasm-worklet` は E0200。
- fmt の正規形: 字下げ 2 空白、LF、末尾に改行一つ。書き手の改行は保つ（自動で折り返さない）。二項演算子・`=`・`->`・`=>`・`..<`・`as`・`at` の両側に空白、`,`・`:` の後に空白一つ、括弧の内側と `uses {Alloc}` の内側は空白なし。並びは 1 行・ブロック形（開き括弧の後で改行、各要素の後に `,`、閉じ括弧は独立の行）・継続形（最初の要素の桁に揃え、末尾の `,` なし）のどれか。空行は最大 1。末尾の `return e` は `e` に、`use a.{b}` は `use a.b` にする。`-> ()` と空の `uses {}` は書かない。

### 6.4 この版で書けないもの

- E0200（主なもの）: trait・effect・handler の宣言、`impl Trait for T`、`handle … with`、`Alloc` 以外の効果、`extern`・`unsafe`、`pub use`、関数値と `.(` の呼び出し（無名関数は `array.from_fn` の引数だけ）、束縛を持つ or パターン、`ser~`、std の外の `target` 宣言、std 以外の依存。
- 言語に無いもの（§19）: スレッド・タスク・`async`・`Sleep`、トレイトオブジェクト・マクロ・高階型、逃げるクロージャ、変更できる大域変数、`Str` の部分文字列・検索、補間の中の式と組み立てた `panic` の文面、総称の型別名、newtype・単位の型、`sample` の struct の入力、警告。

## 7. 標準ライブラリとこの版の制約

std の `pub` の項目、組込み型のメンバ、この版（0.1.0）のコンパイラが E0200 で拒む機能。prelude の外の std の項目は `use` で取り込んでから使う（`use` 無しの `std.math.sqrt(x)` は E0302）。

### 7.1 prelude（`use` 無しで使える）

- `Option[T]`（`None` `Some(x)`）と `Result[T, E]`（`Ok(x)` `Err(e)`）。列挙子は修飾しない（`Option.None` は E0302）。メソッドは `unwrap(move self) -> T`（rt。`None`・`Err` で panic）と `Result` の `map_err(move self, f: fn(move E) -> F) -> Result[T, F]`（関数値を取るので、この版では §7.4 の降下で E0200）。
- `panic("…")`（rt）。効果 `Alloc`（ヒープ。`uses` に書けるのはこの版ではこれだけ）、`Block`（`extern` が塞ぐこと。この版では `uses` に書けない）。
- 境界と derive に書く trait: 演算子 trait（`Add Sub Mul Div Rem Neg BitAnd BitOr BitXor Shl Shr Not`、`WrappingAdd/Sub/Mul`、`SaturatingAdd/Sub/Mul`）、`PartialEq Eq PartialOrd Ord Hash Show Default`、数の trait `AnyNum Num Float Int Unsigned`、`Ordinal`。種の制約 `Copy` `Dup`。
- prelude の名前を取り込み直す（`use std.core.Option`）と E0304。

### 7.2 std のモジュール

| `use` の書き方 | 項目 | 要点 |
|---|---|---|
| `use std.math.{cos, sin}`、または `use std.math` の後 `math.sin(x)` | `exp exp2 log log2 sin cos tan tanh sqrt floor ceil trunc round`: `rt fn f[T: Float](x: T) -> T`、`pow[T: Float](x: T, y: T) -> T` | 全て rt。超越関数は 2 ULP 以内、`sqrt floor ceil trunc round abs min max is_nan is_finite` は全ての変換先でビット一致。浮動小数の剰余は演算子 `%` |
| 〃 | `abs[T: Num](x: T) -> T`、`min[T: AnyNum](x: T, y: T) -> T`、`max`（同じ形） | 整数にも使える。メソッドではない（`x.abs()` は無い） |
| 〃 | `is_nan[T: Float](x: T) -> Bool`、`is_finite`（同じ形） | |
| 〃 | `sum[T: AnyNum, const N: U32](xs: [T; N]) -> T` | `xs[0]` から左へ畳む（全ての変換先で同じ結果）。`N = 0` は `T.ZERO` |
| `use std.dsp.db_to_amp` | `rt fn db_to_amp(db: F32) -> F32` | `10^(db / 20)` |
| `use std.dsp.test.{assert_near, energy, impulse, magnitude_at}` | `fn impulse(n: U32) -> Buf[F32] uses {Alloc}` | テスト用（4 つとも rt でない）。`1.0` の後に `n - 1` 個の `0.0` |
| 〃 | `fn energy(xs: Span[F32], from: U32, to: U32) -> F64` | `[from, to)` の二乗和。範囲外は panic |
| 〃 | `fn magnitude_at(xs: Span[F32], freq: F32, sample_rate: F32) -> F32` | `freq` での DFT の振幅（Goertzel、正規化なし） |
| 〃 | `fn assert_near(a: F64, b: F64, tol: F64)` | `a == b` か `abs(a - b) <= tol` でなければ panic。NaN は失敗 |
| `use std.array` の後 `array.from_fn(…)` | `fn from_fn[T: ?Dup, const N: U32](f: fn(U32) -> T) -> [T; N]` | `f(0)`〜`f(N - 1)` で配列を作る。rt でない。無名関数を書ける唯一の場所 |
| `use std.text.FixedStr` | `struct FixedStr[const N: U32]`（`PartialEq Eq PartialOrd Ord Hash Default`） | 容量 `N` バイトの ASCII 文字列。Copy・ヒープ無し。期待の型があれば文字列リテラルがこの値になる（`var t: FixedStr[16] = "g="`、`t == "on"`） |
| 〃 | `len() -> U32`、`put_str!(s)`、`put_int!(v)`（`T: Int`）、`put_float!(v, d: U32)`（`T: Float`、小数点以下 `d` 桁）、`write_to(inout out: Span[U8]) -> U32` | 全て rt。容量を超えた分は黙って捨てる。リテラルだけを渡すなら型を書く（`t.put_float::[F64]!(1.5, 2)`） |
| `use std.test.{Gen, check, gen}` | `struct Gen[T]`、`fn check[T: Show](cases: U32, g: Gen[T], p: fn(T) -> Bool) uses {Random}`、`gen.f32(lo, hi)`、`gen.u32(lo, hi)`、`gen.pair(a, b) -> Gen[(A, B)]` | `onsa check` は通るが、この版の `onsa test` では E0200（インタプリタに無く、`p` も関数値）。使わず、`for` で値を回して `assert` する |
| `use std.io.{Stdin, Stdout}`、`use std.fs.Fs`、`use std.log.Log`、`use std.random.Random`、`use std.time.Clock` | 効果 | 中身の無い効果（操作は第 2 期）。`use` はできるが `uses {…}` に書くと E0200。この版に入出力は無い |

- `test` は予約語なので、`use std.dsp.test` は E0002。並び（`use std.dsp.test.{impulse}`）で取り込むか、`use std.dsp` の後 `dsp.test.impulse(…)` と書く。

### 7.3 組込み型のメンバ

- 整数 `I8`〜`U64`: 定数 `ZERO ONE MIN MAX`（`Self`）と `BITS`（`U32`）、`I32.default()`（0）。変換 `U8.narrow_from(x) -> Option[U8]`（整数から）、`I32.trunc_from(f)`・`I32.trunc_sat_from(f)`（浮動小数から。0 方向へ切り捨て／飽和）。メソッド `div_euclid(o)`・`rem_euclid(o)`、`checked_add/sub/mul/div/rem/div_euclid/rem_euclid(o) -> Option[Self]`、`checked_shl/shr(n: U32)`、`checked_neg()`（符号付きだけ）。
- 浮動小数 `F32 F64`: 定数 `ZERO ONE PI MAX EPSILON INFINITY NAN`（`MIN` は無く `-F32.MAX`）、`F32.default()`（`0.0`）。`F32.round_from(x)`（任意の数から最近接に丸める）、`F32.from_bits(u)`、`x.to_bits()`。
- 変換: `as` は情報を失わない広げる変換だけ（`U8 as U32`、`U32 as F64`、`F32 as F64`）。他は関数で、`U32 → F32` は `F32.round_from(n)`（`as` は E0411）、`F64 → F32` も `F32.round_from(x)`。`as` で書ける組に関数を使うと E0413。
- 型パラメータでも型の名前から呼ぶ: `T.ZERO`、`T.default()`、`T.round_from(k)`、`T.narrow_from(n)`。
- `[T; N]`: `len() -> U32`、`get(i) -> Option[T]`、`fill!(v)`。`Span[T]` のメソッドも持つ。
- `Span[T]`（`[T; N]` と `Buf[T]` を渡せる。`let`・`for`・`match` の腕に束縛できるのは、元が引数・`for` の束縛・`match` の腕の束縛（とそこから作った束縛）のときだけで、`let o = lp.render(…)` のようなローカルの値から作った `o.out.slice(a, b)` を `let` に置くと E0710。引数に直に渡すか、`Span` を受ける関数に分ける）: `len()`、`get(i)`、`slice(from, to) -> Span[T]`、`fill!(v)`、`copy_from!(other)`、`add_from!(other)`（`T: AnyNum`）。
- `Buf[T]`: `Buf.zeroed(n) -> Buf[T] uses {Alloc}`、添字、`Span[T]` のメソッド。
- `Str`: `len()` だけ（`is_empty` は無く `s.len() == 0`。`as_bytes`・`Str.from_utf8` は E0200）。

```onsa
use std.array
use std.dsp.db_to_amp
use std.dsp.test.{assert_near, energy, impulse}
use std.math.{cos, sum}
use std.text.FixedStr

const N: U32 = 8

// `from_fn` は rt でないので、呼ぶ側も rt でない関数にする
pub fn hann() -> [F32; N] {
  array.from_fn(fn(i: U32) -> F32 {
    0.5 - (0.5 * cos((2.0 * F32.PI * F32.round_from(i)) / F32.round_from(N)))
  })
}

// 表は関数で作り、const でコンパイル時に一度だけ計算する
const HANN: [F32; N] = hann()

pub rt fn gain_label(db: F32) -> FixedStr[16] {
  var t: FixedStr[16] = "g="
  t.put_float!(db_to_amp(db), 3)
  t
}

test "std tour" {
  assert_near(sum(hann()) as F64, 4.0, 1.0e-5)
  assert_near(sum(HANN) as F64, 4.0, 1.0e-5)
  assert gain_label(0.0) == "g=1.000"
  let b = impulse(16)
  assert_near(energy(b, 0, b.len()), 1.0, 0.0)
  assert I32.MAX.checked_add(1) == None
  assert U8.narrow_from(300) == None
}
```

### 7.4 この版が E0200 で拒むもの

全体の一覧は `onsa explain E0200`。**`onsa check` が通っても、`onsa test`・`onsa build` の降下で初めて出る E0200 がある**（下の「降下」）。降下の E0200 は、最後の項を除き、テストから届かない関数も含めてパッケージ全体で調べるので、一つあるとテストが一つも走らない。

検査（`onsa check`）で出るもの:
- trait: `trait` の定義、`impl Trait for Type`（`impl Default for T` だけは書ける）、利用者の trait・`Iter`・`IntoIter`・`Drop` を境界に、`Show` の derive（`struct P: Show`）。
- 効果: `effect`・`handler` の宣言、`handle … with`、`Alloc` 以外を `uses` に（`Stdout`、`Block`、`Random` も）、効果行の変数。
- FFI など: `extern` ブロック、`unsafe`、`Ptr`、`pub use`、std の外の `target fn`。`U32` 以外の const generics（`[const K: I32]`）。
- 配列の長さに式（`[F32; N * 2]`）や式で計算した `const`（`const M: U32 = N * 2` の `M`）を書く形 → リテラルか、値がリテラルの `const` にする。
- 配列・`Span`・`Buf`・`Array` 以外の反復（`Map`・`Set`・`Str`）。Shared の値を持つ型の `const`。`let` の `@mem`。予約語 `clock`・`ser`・`static`。パッケージのルートの `tests/` ディレクトリ。
- flow: クロックの式の中で rt でない関数を呼ぶ（その呼び出しを自分の `let` に束縛すれば `init` で計算される）、派生クロックの N・`par` の範囲・遅延長・`vdelay~` の最大を式で書く（整数リテラルか値がリテラルの `const` に）、`@param` のキーの値がリテラルでない、遅いクロックで計算した Copy でない値を速いクロックで読む（読む名前に `at` を付ける）、境界に `(sample / N)`・`(sample * N)`・`event` のポートを持つ flow の `process`・export（`sample` の flow の中で `.down~(N)`・`.up~(N)` で使う）。

降下（`onsa test`・`onsa build`）で出るもの:
- Shared 型 `Str`・`Bytes`・`Array`・`Map`・`Set`（文字列の補間 `"{x}"` も `Str`）。文字列は `FixedStr[N]` で組み立てる。
- 値になる `match` は、一つの enum の列挙子で分けるだけの形に限る（リテラル・ガード・タプル・struct・入れ子・`|` のパターンは不可）→ 文の `match` で各腕から `var` に代入するか、関数に分ける。束縛を持つ `|` パターン → 腕を分ける。
- 無名関数は `array.from_fn` の引数だけ（その中の `?`・`return` も不可）。関数値（`r.map_err(widen)`、`check(…, p)` のように関数を名前で渡す）、関数値を通した呼び出し、列挙子を関数値に使うこと。
- 値からフィールドを取り出して残りを捨てる形（`move p.a`）。`const` の初期化式に直に書いた `array.from_fn(…)` とブロックの `let` → 関数に包んで `const T: [F32; 8] = make()` と呼ぶ。
- インタプリタに無い std の関数（走らせるテストから届くときだけ）: `std.test.check`・`gen.*`、`Str.len()`、`Bytes.default()`。

C バックエンド（`onsa build`）: `Buf`（`Buf.zeroed`）、`assert_near`、export の引数・返り値はスカラとスカラの `Span` だけ（集成体を返せない）、bulk 領域を持つ flow を他の型に入れる・コピーする。マニフェスト: `lang = "c"`、`kind = "staticlib"`／`"source"`、`fp = "strict"`、`main_frame = "stack"`、`provides` は `Alloc` だけ、std 以外の依存・`bind`・`memory.bulk`・予算は不可。

