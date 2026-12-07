///| 前端：lexer → parser → AST → 高階 IR → 去高級 IR（低階指令序列）。
///
/// 這一段刻意做成「可自我診斷」的：每個階段都能輸出統計（token 數、
/// 重複率、死碼率），並把技術債（debt）量化成可比較的分數，讓
/// `debug / 去重 / 減債 / 清死碼` 成為可測量的工程動作，而不是口號。

///|
/// ---- 1. Lexer ----
#derive(Debug, Eq)
pub(all) enum TokenKind {
  TInt(Int32)
  TIdent(String)
  TPlus
  TMinus
  TStar
  TSlash
  TLParen
  TRParen
  TLBracket
  TRBracket
  TComma
  TLBrace
  TRBrace
  TEof
}

///|
pub(all) struct Token {
  kind : TokenKind
  line : Int32
  col : Int32
}

///|
pub fn Token::show(self : Token) -> String {
  let k = match self.kind {
    TInt(n) => "Int(\{n})"
    TIdent(s) => "Ident(\{s})"
    TPlus => "+"
    TMinus => "-"
    TStar => "*"
    TSlash => "/"
    TLParen => "("
    TRParen => ")"
    TLBracket => "["
    TRBracket => "]"
    TComma => ","
    TLBrace => "{"
    TRBrace => "}"
    TEof => "EOF"
  }
  "\{k}@\{self.line}:\{self.col}"
}

///|
/// 診斷（除錯用）：訊息 + 位置 + 修復建議。
pub(all) struct Diagnostic {
  stage : String
  line : Int32
  col : Int32
  message : String
  hint : String
}

///|
pub fn Diagnostic::show(self : Diagnostic) -> String {
  let at = self.line.to_string() + ":" + self.col.to_string()
  "[" + self.stage + "] " + at + " " + self.message + " | hint: " + self.hint
}

///|
/// 十進位字串 → 整數（避免額外依賴，並保持錯誤可控）。
fn parse_int_digits(s : String) -> Int32 {
  let chars = s.to_array()
  let mut v = 0
  for c in chars {
    let d = c.to_int() - 48
    if d >= 0 && d <= 9 {
      v = v * 10 + d
    }
  }
  v
}

///|
/// 詞法分析：支援十進位整數、識別字（含 `_` 與數字尾碼）、單字元運算符。
pub fn lex(src : String) -> (Array[Token], Array[Diagnostic]) {
  let toks : Array[Token] = []
  let diags : Array[Diagnostic] = []
  let chars : Array[Char] = src.to_array()
  let n = chars.length()
  let mut i = 0
  let mut line = 1
  let mut col = 1
  let is_digit = fn(c : Char) {
    let code = c.to_int()
    code >= 48 && code <= 57
  }
  let is_alpha = fn(c : Char) {
    let code = c.to_int()
    (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || code == 95
  }
  while i < n {
    let c = chars[i]
    if c == '\n' {
      line = line + 1
      col = 1
      i = i + 1
    } else if c == ' ' || c == '\t' || c == '\r' {
      col = col + 1
      i = i + 1
    } else if is_digit(c) {
      let start = i
      let startcol = col
      while i < n && is_digit(chars[i]) {
        i = i + 1
        col = col + 1
      }
      let s = String::from_array(chars[start:i])
      toks.push({ kind: TInt(parse_int_digits(s)), line, col: startcol, })
    } else if is_alpha(c) {
      let start = i
      let startcol = col
      while i < n && (is_alpha(chars[i]) || is_digit(chars[i])) {
        i = i + 1
        col = col + 1
      }
      toks.push({
        kind: TIdent(String::from_array(chars[start:i])),
        line,
        col: startcol,
      })
    } else {
      let k = match c {
        '+' => Some(TPlus)
        '-' => Some(TMinus)
        '*' => Some(TStar)
        '/' => Some(TSlash)
        '(' => Some(TLParen)
        ')' => Some(TRParen)
        '[' => Some(TLBracket)
        ']' => Some(TRBracket)
        ',' => Some(TComma)
        '{' => Some(TLBrace)
        '}' => Some(TRBrace)
        _ => None
      }
      match k {
        Some(kind) => {
          toks.push({ kind, line, col, })
          i = i + 1
          col = col + 1
        }
        None => {
          diags.push({
            stage: "lex",
            line,
            col,
            message: "unrecognized character '\{c}'",
            hint: "只支援 + - * / ( ) [ ] , 與英數識別字",
          })
          i = i + 1
          col = col + 1
        }
      }
    }
  }
  toks.push({ kind: TEof, line, col, })
  (toks, diags)
}

///|
/// ---- 2. AST ----
#derive(Debug, Eq)
pub(all) enum Ast {
  ANum(Int32)
  ARep(Int32) // `e_k` 的簡寫
  ALit(String)
  ABin(Char, Ast, Ast)
  ANeg(Ast)
  ACall(String, Array[Ast])
  AList(Array[Ast])
}

///|
pub fn Ast::show(self : Ast) -> String {
  match self {
    ANum(n) => n.to_string()
    ARep(i) => "rep\{i}"
    ALit(s) => s
    ABin(op, a, b) => "(\{a.show()} \{op} \{b.show()})"
    ANeg(a) => "-(\{a.show()})"
    ACall(f, args) => {
      let ps : Array[String] = []
      for a in args {
        ps.push(a.show())
      }
      "\{f}(\{ps.join(", ")})"
    }
    AList(xs) => {
      let ps : Array[String] = []
      for x in xs {
        ps.push(x.show())
      }
      "[\{ps.join(", ")}]"
    }
  }
}

///|
/// AST 節點數（減債指標的基準量）。
pub fn Ast::size(self : Ast) -> Int32 {
  match self {
    ANum(_) | ARep(_) | ALit(_) => 1
    ABin(_, a, b) => 1 + a.size() + b.size()
    ANeg(a) => 1 + a.size()
    ACall(_, args) => {
      let mut s = 1
      for a in args {
        s = s + a.size()
      }
      s
    }
    AList(xs) => {
      let mut s = 1
      for x in xs {
        s = s + x.size()
      }
      s
    }
  }
}

///|
/// ---- 3. Parser：遞迴下降 + 優先級爬升 ----
priv struct Parser {
  toks : Array[Token]
  mut pos : Int32
  mut diags : Array[Diagnostic]
}

///|
fn Parser::peek(self : Parser) -> Token {
  if self.pos < self.toks.length() {
    self.toks[self.pos]
  } else {
    { kind: TEof, line: 0, col: 0, }
  }
}

///|
fn Parser::advance(self : Parser) -> Token {
  let t = self.peek()
  self.pos = self.pos + 1
  t
}

///|
fn Parser::error(self : Parser, t : Token, msg : String, hint : String) -> Unit {
  let d : Array[Diagnostic] = []
  d.push_iter(self.diags.iter())
  d.push({ stage: "parse", line: t.line, col: t.col, message: msg, hint, })
  self.diags = d
}

///|
/// expr := term (('+'|'-') term)*
fn Parser::parse_expr(self : Parser) -> Ast {
  let mut left = self.parse_term()
  let mut go = true
  while go {
    let k = self.peek().kind
    if k == TPlus {
      let _ = self.advance()
      left = ABin('+', left, self.parse_term())
    } else if k == TMinus {
      let _ = self.advance()
      left = ABin('-', left, self.parse_term())
    } else {
      go = false
    }
  }
  left
}

///|
/// term := unary (('*'|'/') unary)*
fn Parser::parse_term(self : Parser) -> Ast {
  let mut left = self.parse_unary()
  let mut go = true
  while go {
    let k = self.peek().kind
    if k == TStar {
      let _ = self.advance()
      left = ABin('*', left, self.parse_unary())
    } else if k == TSlash {
      let _ = self.advance()
      left = ABin('/', left, self.parse_unary())
    } else {
      go = false
    }
  }
  left
}

///|
/// unary := '-' unary | atom
fn Parser::parse_unary(self : Parser) -> Ast {
  let t = self.peek()
  if t.kind == TMinus {
    let _ = self.advance()
    ANeg(self.parse_unary())
  } else {
    self.parse_atom()
  }
}

///|
/// atom := int | ident | ident'(' args ')' | '[' args ']' | '(' expr ')'
fn Parser::parse_atom(self : Parser) -> Ast {
  let t = self.advance()
  match t.kind {
    TInt(n) => ANum(n)
    TLParen => {
      let e = self.parse_expr()
      let close = self.advance()
      if close.kind != TRParen {
        self.error(
          close,
          "expected ')' but found \{close.show()}",
          "檢查括號是否配對",
        )
      }
      e
    }
    TLBracket => {
      let items : Array[Ast] = []
      if self.peek().kind != TRBracket {
        items.push(self.parse_expr())
        let mut more = true
        while more {
          if self.peek().kind == TComma {
            let _ = self.advance()
            items.push(self.parse_expr())
          } else {
            more = false
          }
        }
      }
      let close = self.advance()
      if close.kind != TRBracket {
        self.error(
          close,
          "expected ']' but found \{close.show()}",
          "方括號用於交換子 [x,y] 或列表",
        )
      }
      if items.length() == 2 {
        // `[x,y]` 是交換子的語法糖
        ACall("comm", items)
      } else {
        AList(items)
      }
    }
    TIdent(name) =>
      if self.peek().kind == TLParen {
        let _ = self.advance()
        let args : Array[Ast] = []
        if self.peek().kind != TRParen {
          args.push(self.parse_expr())
          let mut more = true
          while more {
            if self.peek().kind == TComma {
              let _ = self.advance()
              args.push(self.parse_expr())
            } else {
              more = false
            }
          }
        }
        let close = self.advance()
        if close.kind != TRParen {
          self.error(
            close, "expected ')' after arguments", "函式呼叫需要收尾括號",
          )
        }
        ACall(name, args)
      } else {
        ALit(name)
      }
    _ => {
      self.error(
        t,
        "unexpected token \{t.show()}",
        "期望整數、識別字、'(' 或 '['",
      )
      ANum(0)
    }
  }
}

///|
/// 解析入口：回傳 (AST, 診斷)。診斷非空即代表前端發現錯誤。
pub fn parse(src : String) -> (Ast, Array[Diagnostic]) {
  let (toks, lex_diags) = lex(src)
  let p : Parser = { toks, pos: 0, diags: lex_diags, }
  let ast = p.parse_expr()
  let tail = p.peek()
  if tail.kind != TEof {
    p.error(
      tail,
      "trailing input: \{tail.show()}",
      "多餘的輸入；檢查運算符與括號",
    )
  }
  (ast, p.diags)
}

///|
/// ---- 4. AST → 高階 IR ----
#derive(Debug, Eq)
pub(all) enum Ir {
  Load(Int32)
  Lit(Double)
  Add(Ir, Ir)
  Mul(Ir, Ir)
  Neg(Ir)
  Scale(Double, Ir)
  Comm(Ir, Ir)
  Assoc(Ir, Ir, Ir)
  Tr(Ir)
  Wt(Ir)
  Qso(Ir)
  Seq(Ir, Ir)
  Sum(Array[Ir])
  Ret(Ir)
}

///|
pub fn Ir::show(self : Ir) -> String {
  match self {
    Load(i) => "load e\{i}"
    Lit(x) => "lit \{x.to_string()}"
    Add(a, b) => "add(\{a.show()}, \{b.show()})"
    Mul(a, b) => "mul(\{a.show()}, \{b.show()})"
    Neg(a) => "neg(\{a.show()})"
    Scale(c, a) => "scale(\{c.to_string()}, \{a.show()})"
    Comm(a, b) => "comm(\{a.show()}, \{b.show()})"
    Assoc(a, b, c) => "assoc(\{a.show()}, \{b.show()}, \{c.show()})"
    Tr(a) => "trace(\{a.show()})"
    Wt(a) => "weight(\{a.show()})"
    Qso(a) => "qso(\{a.show()})"
    Seq(a, b) => "seq(\{a.show()}; \{b.show()})"
    Sum(xs) => {
      let ps : Array[String] = []
      for x in xs {
        ps.push(x.show())
      }
      "sum[\{ps.join("; ")}]"
    }
    Ret(a) => "ret(\{a.show()})"
  }
}

///|
fn lower_ast(a : Ast) -> Ir {
  match a {
    ANum(n) => Lit(n.to_double())
    ARep(i) => Load(i)
    ALit(name) =>
      // e0/e1/... 直接識別；其他名字視為權重符號（保守：0 號基）
      if name.length() >= 2 && name[0:1] == "e" {
        let idx = parse_index(name)
        match idx {
          Some(i) => Load(i)
          None => Load(0)
        }
      } else {
        Load(0)
      }
    ABin('+', x, y) => Add(lower_ast(x), lower_ast(y))
    ABin('-', x, y) => Add(lower_ast(x), Neg(lower_ast(y)))
    ABin('*', x, y) => Mul(lower_ast(x), lower_ast(y))
    ABin('/', x, y) =>
      // 除法僅在分母為常數時降級（強度削減為乘法）；否則保守降為乘法
      match y {
        ANum(k) =>
          if k != 0 {
            Scale(1.0 / k.to_double(), lower_ast(x))
          } else {
            Lit(0.0)
          }
        _ => Mul(lower_ast(x), lower_ast(y))
      }
    ABin(_, x, y) => Add(lower_ast(x), lower_ast(y))
    ANeg(x) => Neg(lower_ast(x))
    ACall("seq", args) =>
      if args.length() == 2 {
        Seq(lower_ast(args[0]), lower_ast(args[1]))
      } else {
        Load(0)
      }
    ACall("comm", args) =>
      if args.length() == 2 {
        Comm(lower_ast(args[0]), lower_ast(args[1]))
      } else {
        Load(0)
      }
    ACall("tau", args) =>
      if args.length() == 1 {
        Tr(lower_ast(args[0]))
      } else {
        Load(0)
      }
    ACall("wt", args) =>
      if args.length() == 1 {
        Wt(lower_ast(args[0]))
      } else {
        Load(0)
      }
    ACall("qso", args) =>
      if args.length() == 1 {
        Qso(lower_ast(args[0]))
      } else {
        Load(0)
      }
    ACall("assoc", args) =>
      if args.length() == 3 {
        Assoc(lower_ast(args[0]), lower_ast(args[1]), lower_ast(args[2]))
      } else {
        Load(0)
      }
    ACall("sum", args) => {
      let xs : Array[Ir] = []
      for a in args {
        xs.push(lower_ast(a))
      }
      Sum(xs)
    }
    ACall(_, args) =>
      if args.length() > 0 {
        lower_ast(args[0])
      } else {
        Load(0)
      }
    AList(xs) => {
      let ys : Array[Ir] = []
      for x in xs {
        ys.push(lower_ast(x))
      }
      Sum(ys)
    }
  }
}

///|
/// 解析 `e12` 這類型別名中的索引。
fn parse_index(name : String) -> Int32? {
  let digits : Array[Char] = []
  let chars = name.to_array()
  for i in 1..<chars.length() {
    let c = chars[i]
    let code = c.to_int()
    if code >= 48 && code <= 57 {
      digits.push(c)
    }
  }
  if digits.length() == 0 {
    return None
  }
  Some(parse_int_digits(String::from_array(digits)))
}

///|
/// 高階 IR 建構（含 `Ret` 終止符與 `Sum` 展開成樹）。
pub fn build_ir_public(a : Ast) -> Ir {
  build_ir(a)
}

///|
fn build_ir(a : Ast) -> Ir {
  let body = lower_ast(a)
  let flattened = flatten_sums(body)
  Ret(flattened)
}

///|
fn flatten_sums(a : Ir) -> Ir {
  match a {
    Sum(xs) =>
      if xs.length() == 0 {
        Lit(0.0)
      } else if xs.length() == 1 {
        flatten_sums(xs[0])
      } else {
        let out : Array[Ir] = []
        for x in xs {
          out.push(flatten_sums(x))
        }
        Sum(out)
      }
    Add(x, y) => Add(flatten_sums(x), flatten_sums(y))
    Mul(x, y) => Mul(flatten_sums(x), flatten_sums(y))
    Neg(x) => Neg(flatten_sums(x))
    Scale(c, x) => Scale(c, flatten_sums(x))
    Comm(x, y) => Comm(flatten_sums(x), flatten_sums(y))
    Assoc(x, y, z) => Assoc(flatten_sums(x), flatten_sums(y), flatten_sums(z))
    Tr(x) => Tr(flatten_sums(x))
    Wt(x) => Wt(flatten_sums(x))
    Qso(x) => Qso(flatten_sums(x))
    Seq(a, b) => Seq(flatten_sums(a), flatten_sums(b))
    Ret(x) => Ret(flatten_sums(x))
    other => other
  }
}

///| ---- 5. IR 降級 / 去高級 IR ----

///|
/// 低階指令：線性化、顯式暫存器（三地址碼），供後端或解釋器使用。
#derive(Debug, Eq)
pub(all) enum Op {
  OLoad(Int32)
  OLit(Double)
  OAdd(Int32, Int32, Int32)
  OMul(Int32, Int32, Int32)
  ONeg(Int32, Int32)
  OComm(Int32, Int32, Int32)
  OAssoc(Int32, Int32, Int32, Int32)
  OTr(Int32, Int32)
  OWt(Int32, Int32)
  OQso(Int32, Int32)
  ORet(Int32)
}

///|
pub(all) struct Program {
  ops : Array[Op]
  /// 每個暫存器的產生節點（用於 CSE 鍵）。
  keys : Array[String]
  reg_count : Int32
  /// 最佳化統計。
  folded : Int32
  cse_hits : Int32
  dead_ops : Int32
}

///|
pub fn Op::show(self : Op) -> String {
  match self {
    OLoad(i) => "t<-load e\{i}"
    OLit(x) => "t<-\{x.to_string()}"
    OAdd(a, b, d) => "r\{d}<-r\{a}+r\{b}"
    OMul(a, b, d) => "r\{d}<-r\{a}*r\{b}"
    ONeg(a, d) => "r\{d}<-neg r\{a}"
    OComm(a, b, d) => "r\{d}<-comm(r\{a},r\{b})"
    OAssoc(a, b, c, d) => "r\{d}<-assoc(r\{a},r\{b},r\{c})"
    OTr(a, d) => "r\{d}<-tr r\{a}"
    OWt(a, d) => "r\{d}<-wt r\{a}"
    OQso(a, d) => "r\{d}<-qso r\{a}"
    ORet(a) => "ret r\{a}"
  }
}

///|
/// 編譯器狀態：暫存器池 + 去重表 + 摺疊計數。
priv struct Ctx {
  mut ops : Array[Op]
  mut keys : Array[String]
  mut nreg : Int32
  mut folded : Int32
  mut cse_hits : Int32
}

///|
/// 產生新暫存器。
fn Ctx::fresh(self : Ctx, key : String) -> Int32 {
  let r = self.nreg
  self.nreg = self.nreg + 1
  let k : Array[String] = []
  k.push_iter(self.keys.iter())
  while k.length() < self.nreg {
    k.push("?")
  }
  k[r] = key
  self.keys = k
  r
}

///|
/// 查表（CSE / 去重）：若同鍵暫存器已存在則回傳之。
fn Ctx::lookup(self : Ctx, key : String) -> Int32? {
  for i in 0..<self.keys.length() {
    if self.keys[i] == key && self.keys[i] != "?" {
      return Some(i)
    }
  }
  None
}

///|
/// 降級：IR → 三地址碼，同時做常數摺疊、CSE 去重、強度削減。
fn lower_ir(ctx : Ctx, a : Ir) -> Int32 {
  match a {
    Load(i) => {
      let key = "load\{i}"
      match ctx.lookup(key) {
        Some(r) => {
          ctx.cse_hits = ctx.cse_hits + 1
          r
        }
        None => {
          let r = ctx.fresh(key)
          let ops : Array[Op] = []
          ops.push_iter(ctx.ops.iter())
          ops.push(OLoad(i))
          ctx.ops = ops
          r
        }
      }
    }
    Lit(x) => {
      let key = "lit\{x.to_string()}"
      match ctx.lookup(key) {
        Some(r) => {
          ctx.cse_hits = ctx.cse_hits + 1
          r
        }
        None => {
          let r = ctx.fresh(key)
          let ops : Array[Op] = []
          ops.push_iter(ctx.ops.iter())
          ops.push(OLit(x))
          ctx.ops = ops
          r
        }
      }
    }
    Add(x, y) => lower_bin(ctx, "add", x, y, true)
    Mul(x, y) => lower_bin(ctx, "mul", x, y, false)
    Comm(x, y) => lower_bin(ctx, "comm", x, y, false)
    Neg(x) => {
      let r = lower_ir(ctx, x)
      let key = "neg(\{r})"
      match ctx.lookup(key) {
        Some(q) => {
          ctx.cse_hits = ctx.cse_hits + 1
          q
        }
        None => {
          let d = ctx.fresh(key)
          let ops : Array[Op] = []
          ops.push_iter(ctx.ops.iter())
          ops.push(ONeg(r, d))
          ctx.ops = ops
          d
        }
      }
    }
    Scale(c, x) =>
      // 強度削減：scale(c, lit 1) 直接消去
      match x {
        Lit(v) => {
          ctx.folded = ctx.folded + 1
          let key = "lit\{c * v}"
          match ctx.lookup(key) {
            Some(r) => {
              ctx.cse_hits = ctx.cse_hits + 1
              r
            }
            None => {
              let r = ctx.fresh(key)
              let ops : Array[Op] = []
              ops.push_iter(ctx.ops.iter())
              ops.push(OLit(c * v))
              ctx.ops = ops
              r
            }
          }
        }
        _ => {
          let r = lower_ir(ctx, x)
          let _ = c
          r
        }
      }
    Assoc(x, y, z) => {
      let rx = lower_ir(ctx, x)
      let ry = lower_ir(ctx, y)
      let rz = lower_ir(ctx, z)
      let key = "assoc(\{rx},\{ry},\{rz})"
      match ctx.lookup(key) {
        Some(q) => {
          ctx.cse_hits = ctx.cse_hits + 1
          q
        }
        None => {
          let d = ctx.fresh(key)
          let ops : Array[Op] = []
          ops.push_iter(ctx.ops.iter())
          ops.push(OAssoc(rx, ry, rz, d))
          ctx.ops = ops
          d
        }
      }
    }
    Tr(x) => lower_un(ctx, "tr", x, true)
    Wt(x) => lower_un(ctx, "wt", x, true)
    Qso(x) => lower_un(ctx, "qso", x, true)
    Sum(xs) => {
      if xs.length() == 0 {
        return lower_ir(ctx, Lit(0.0))
      }
      let mut acc = lower_ir(ctx, xs[0])
      for i in 1..<xs.length() {
        let r = lower_ir(ctx, xs[i])
        let key = "add(\{acc},\{r})"
        match ctx.lookup(key) {
          Some(q) => {
            ctx.cse_hits = ctx.cse_hits + 1
            acc = q
          }
          None => {
            let d = ctx.fresh(key)
            let ops : Array[Op] = []
            ops.push_iter(ctx.ops.iter())
            ops.push(OAdd(acc, r, d))
            ctx.ops = ops
            acc = d
          }
        }
      }
      acc
    }
    // seq(a, b)：a 純為副作用（其結果不被使用 ⇒ 天生死碼），回傳 b
    Seq(a, b) => {
      let _ = lower_ir(ctx, a)
      lower_ir(ctx, b)
    }
    Ret(x) => lower_ir(ctx, x)
  }
}

///|
fn lower_bin(ctx : Ctx, tag : String, x : Ir, y : Ir, additive : Bool) -> Int32 {
  // 常數摺疊
  match (x, y) {
    (Lit(a), Lit(b)) => {
      ctx.folded = ctx.folded + 1
      let v = if additive { a + b } else { a * b }
      return lower_ir(ctx, Lit(v))
    }
    (Lit(0.0), _) => if additive { return lower_ir(ctx, y) }
    (_, Lit(0.0)) => if additive { return lower_ir(ctx, x) }
    (_, Lit(1.0)) => if !additive { return lower_ir(ctx, x) }
    (Lit(1.0), _) => if !additive { return lower_ir(ctx, y) }
    _ => ()
  }
  let rx = lower_ir(ctx, x)
  let ry = lower_ir(ctx, y)
  // 代數恆等：comm(x,x)=0
  if tag == "comm" && rx == ry {
    return lower_ir(ctx, Lit(0.0))
  }
  let key = if additive {
    // 加法交換律 → 正規化鍵，讓 a+b 與 b+a 共用
    if rx <= ry {
      "\{tag}(\{rx},\{ry})"
    } else {
      "\{tag}(\{ry},\{rx})"
    }
  } else {
    "\{tag}(\{rx},\{ry})"
  }
  match ctx.lookup(key) {
    Some(q) => {
      ctx.cse_hits = ctx.cse_hits + 1
      q
    }
    None => {
      let d = ctx.fresh(key)
      let ops : Array[Op] = []
      ops.push_iter(ctx.ops.iter())
      ops.push(
        if additive {
          OAdd(rx, ry, d)
        } else if tag == "comm" {
          OComm(rx, ry, d)
        } else {
          OMul(rx, ry, d)
        },
      )
      ctx.ops = ops
      d
    }
  }
}

///|
fn lower_un(ctx : Ctx, tag : String, x : Ir, pure : Bool) -> Int32 {
  let r = lower_ir(ctx, x)
  let key = "\{tag}(\{r})"
  match ctx.lookup(key) {
    Some(q) => {
      ctx.cse_hits = ctx.cse_hits + 1
      q
    }
    None => {
      let d = ctx.fresh(key)
      let ops : Array[Op] = []
      ops.push_iter(ctx.ops.iter())
      let op = if tag == "tr" {
        OTr(r, d)
      } else if tag == "wt" {
        OWt(r, d)
      } else {
        OQso(r, d)
      }
      let _ = pure
      ops.push(op)
      ctx.ops = ops
      d
    }
  }
}

///|
/// 編譯：AST → 高階 IR → 低階程式。
pub fn compile(src : String) -> (Program, Ast, Array[Diagnostic]) {
  let (ast, diags) = parse(src)
  let ir = build_ir(ast)
  let ctx : Ctx = { ops: [], keys: [], nreg: 0, folded: 0, cse_hits: 0, }
  let root = lower_ir(ctx, ir)
  let all : Array[Op] = []
  all.push_iter(ctx.ops.iter())
  all.push(ORet(root))
  let dead = dead_ops(all, root, ctx.nreg)
  let prog : Program = {
    ops: all,
    keys: ctx.keys,
    reg_count: ctx.nreg,
    folded: ctx.folded,
    cse_hits: ctx.cse_hits,
    dead_ops: dead.length(),
  }
  (prog, ast, diags)
}

///|
/// 死碼分析：從 `ORet` 反向可達性，回傳不可達的指令（清死碼的依據）。
pub fn dead_ops(ops : Array[Op], _root : Int32, _nreg : Int32) -> Array[Op] {
  let live = Array::make(_nreg + 1, false)
  // 反向掃描：ret 的來源為活；計算指令的目的暫存器若活則其來源活
  let mut i = ops.length() - 1
  while i >= 0 {
    match ops[i] {
      ORet(a) => live[a] = true
      OLoad(_) | OLit(_) => ()
      OAdd(a, b, d) | OMul(a, b, d) | OComm(a, b, d) =>
        if live[d] {
          live[a] = true
          live[b] = true
        }
      ONeg(a, d) | OTr(a, d) | OWt(a, d) | OQso(a, d) =>
        if live[d] {
          live[a] = true
        }
      OAssoc(a, b, c, d) =>
        if live[d] {
          live[a] = true
          live[b] = true
          live[c] = true
        }
    }
    i = i - 1
  }
  let dead : Array[Op] = []
  for i in 0..<ops.length() {
    let is_dead = match ops[i] {
      ORet(_) => false
      OLoad(_) | OLit(_) => false
      OAdd(_, _, d) | OMul(_, _, d) | OComm(_, _, d) => !live[d]
      ONeg(_, d) | OTr(_, d) | OWt(_, d) | OQso(_, d) => !live[d]
      OAssoc(_, _, _, d) => !live[d]
    }
    if is_dead {
      dead.push(ops[i])
    }
  }
  dead
}

///|
/// 清理：移除死指令（清死碼後的乾淨程式）。
pub fn clean_program(p : Program) -> Program {
  let root = live_root(p)
  let dead = dead_ops(p.ops, root, p.reg_count)
  let result : Array[Op] = []
  for op in p.ops {
    let mut drop = false
    match op {
      ORet(_) => ()
      _ =>
        for d in dead {
          if d == op {
            drop = true
          }
        }
    }
    if !drop {
      result.push(op)
    }
  }
  { ..p, ops: result, dead_ops: 0, }
}

///|
fn live_root(p : Program) -> Int32 {
  let last = p.ops.length() - 1
  if last >= 0 {
    match p.ops[last] {
      ORet(a) => a
      _ => 0
    }
  } else {
    0
  }
}

///|
/// 技術債度量：重複率、死碼率、摺疊節約。
pub(all) struct DebtReport {
  nodes : Int32
  regs : Int32
  cse_hits : Int32
  folded : Int32
  dead : Int32
  duplicate_ratio : Double
  dead_ratio : Double
  score : Double
}

///|
pub fn DebtReport::show(self : DebtReport) -> String {
  "nodes=\{self.nodes} regs=\{self.regs} cse_hits=\{self.cse_hits} folded=\{self.folded} dead=\{self.dead} dup=\{self.duplicate_ratio} dead_ratio=\{self.dead_ratio} score=\{self.score}"
}

///|
/// 計算技術債（0 最好）：分數 = 重複率 + 死碼率 + 正規化節點殘留。
pub fn debt_report(ast : Ast, p : Program) -> DebtReport {
  let nodes = ast.size()
  let calls = p.ops.length()
  let dup = if calls > 0 {
    p.cse_hits.to_double() / calls.to_double()
  } else {
    0.0
  }
  let deadr = if calls > 0 {
    p.dead_ops.to_double() / calls.to_double()
  } else {
    0.0
  }
  let residual = if nodes > 0 {
    (p.reg_count.to_double() - p.folded.to_double()) / nodes.to_double()
  } else {
    0.0
  }
  {
    nodes,
    regs: p.reg_count,
    cse_hits: p.cse_hits,
    folded: p.folded,
    dead: p.dead_ops,
    duplicate_ratio: dup,
    dead_ratio: deadr,
    score: 0.4 * dup +
    0.4 * deadr +
    0.2 * (if residual > 0.0 { residual } else { 0.0 }),
  }
}

///|
/// 直譯低階程式（驗證編譯正確性：IR 與 AST 求值結果必須一致）。
pub fn run_program(p : Program, a : Alg) -> Array[Double] {
  let n = a.n()
  let regs = Array::makei(p.reg_count + 1, fn(_) { Array::make(n, 0.0) })
  let mut out = Array::make(n, 0.0)
  for op in p.ops {
    match op {
      OLoad(i) => regs[p.index_of(op)] = Individual::pure(n, i).x
      OLit(x) => {
        let v = Array::make(n, 0.0)
        v[0] = x
        regs[p.index_of(op)] = v
      }
      OAdd(x, y, d) =>
        regs[d] = Array::makei(n, fn(i) { regs[x][i] + regs[y][i] })
      OMul(x, y, d) => regs[d] = a.mul(regs[x], regs[y])
      ONeg(x, d) => regs[d] = Array::makei(n, fn(i) { -regs[x][i] })
      OComm(x, y, d) => regs[d] = a.commutator(regs[x], regs[y])
      OAssoc(x, y, z, d) => regs[d] = a.assoc_defect(regs[x], regs[y], regs[z])
      OTr(x, d) => {
        let t = a.trace(regs[x])
        let v = Array::make(n, 0.0)
        v[0] = t
        regs[d] = v
      }
      OWt(x, d) => {
        let mut w = 0.0
        for i in 0..<n {
          w = w + regs[x][i] * a.deg[i]
        }
        let v = Array::make(n, 0.0)
        v[0] = w
        regs[d] = v
      }
      OQso(x, d) => {
        let q = QSO::from_alg(a)
        regs[d] = q.apply(regs[x])
      }
      ORet(x) => out = regs[x]
    }
  }
  out
}

///|
/// 指令 → 目的暫存器的映射（線性掃描，供直譯器使用）。
fn Program::index_of(self : Program, target : Op) -> Int32 {
  // 暫存器編號按指令順序遞增地分配；OLoad/OLit 的目的暫存器即其序號
  let mut idx = 0
  for op in self.ops {
    if op == target {
      return idx
    }
    match op {
      ORet(_) => ()
      _ => idx = idx + 1
    }
  }
  idx
}
