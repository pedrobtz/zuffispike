test_that("the declaration parser builds a type table", {
  src <- c(
    '# 1 "lib.h"',
    "typedef unsigned long size_t;",
    "typedef struct node { int x : 3; struct node *next; const char *name[4]; } node_t;",
    "typedef int (*cmp_fn)(const void *, const void *);",
    "enum color { RED, GREEN = 2 + 1, BLUE };",
    "extern int counter __attribute__((visibility(\"default\")));",
    "int f(int a[], void (*cb)(int), ...) __asm__(\"_f\");",
    "unsigned long long int g(void);",
    "static inline int h(int x) { return x + 1; }",
    "struct __attribute__((packed)) wire { char tag; int len; };",
    "#pragma pack(push, 1)",
    "struct pk { char a; double b; };",
    "#pragma pack(pop)",
    "struct after { char a; double b; };"
  )
  tab <- spike_decl_table(src)
  ty <- function(kind, name) tab$type[tab$kind == kind & tab$name == name]
  expect_identical(attr(tab, "errors"), character())
  expect_identical(ty("typedef", "size_t"), "unsigned long")
  expect_identical(
    ty("struct", "node"),
    "{x: int : 3; next: ptr(struct node); name: array[4](ptr(const char))}"
  )
  expect_identical(ty("typedef", "node_t"), "struct node")
  expect_identical(ty("typedef", "cmp_fn"), "ptr(fn(ptr(const void), ptr(const void)) -> int)")
  expect_identical(ty("enum", "color"), "{RED, GREEN, BLUE}")
  expect_identical(ty("enumerator", "GREEN"), "2 + 1")
  expect_identical(ty("variable", "counter"), "int")
  expect_identical(ty("function", "f"), "fn(ptr(int), ptr(fn(int) -> void), ...) -> int")
  expect_identical(ty("function", "g"), "fn() -> unsigned long long")
  expect_identical(ty("function", "h"), "fn(int) -> int")
  expect_identical(ty("struct", "wire"), "{tag: char; len: int} @packed")
  expect_identical(ty("struct", "pk"), "{a: char; b: double} pack(1)")
  expect_identical(ty("struct", "after"), "{a: char; b: double}")
  expect_true(all(tab$file == "lib.h"))
})

test_that("tables compare with and without typedef resolution", {
  a <- spike_decl_table(c("typedef signed char int8_t;", "typedef int8_t small;", "int f(small);"))
  b <- spike_decl_table(c("typedef signed char small;", "int f(small);", "int g(void);"))
  d <- spike_compare_tables(a, b)
  expect_setequal(d$name, c("int8_t", "small", "g"))
  expect_true(d$same_resolved[d$name == "small"])
  expect_false(d$same_resolved[d$name == "g"])
})

test_that("the packed check fires when the output lost the packing", {
  h <- tempfile(fileext = ".h")
  on.exit(unlink(h))
  writeLines(c("#pragma pack(push, 1)", "struct s { char a; int b; };", "#pragma pack(pop)"), h)
  lost <- c(sprintf('# 1 "%s"', h), "struct s { char a; int b; };")
  kept <- c(sprintf('# 1 "%s"', h), "#pragma pack(push, 1)", "struct s { char a; int b; };")
  expect_identical(spike_packed_check(lost), h)
  expect_identical(spike_packed_check(kept), character())
})

test_that("c2mir and cc preprocess a header with includes and macros", {
  skip_on_cran()
  tool <- Sys.getenv("ZUFFISPIKE_C2MIR_PP")
  skip_if(!nzchar(tool) || !file.exists(tool), "c2mir-pp not built")
  d <- tempfile("q4")
  dir.create(d)
  on.exit(unlink(d, recursive = TRUE))
  writeLines(c("#include \"inner.h\"", "#ifdef __GNUC__", "struct __attribute__((packed)) p { char a; int b; };",
               "#else", "struct p { char a; int b; };", "#endif", "my_t get(void);"),
             file.path(d, "outer.h"))
  writeLines(c("#include <stddef.h>", "typedef size_t my_t;"), file.path(d, "inner.h"))
  plain <- spike_c2mir_pp("outer.h", d)
  expect_true(plain$ok)
  gnu <- spike_c2mir_pp("outer.h", d, c(`__GNUC__` = "4"))
  cc <- spike_cc_pp("outer.h", d)
  expect_true(cc$ok)
  tp <- spike_decl_table(plain$text)
  tg <- spike_decl_table(gnu$text)
  tc <- spike_decl_table(cc$text)
  expect_identical(tp$type[tp$name == "p"], "{a: char; b: int}")
  expect_identical(tg$type[tg$name == "p"], "{a: char; b: int} @packed")
  expect_identical(tc$type[tc$name == "get"], tp$type[tp$name == "get"])
  expect_identical(basename(spike_packed_check(plain$text)), "outer.h")
  expect_identical(spike_packed_check(gnu$text), character())
  missing <- spike_c2mir_pp("no-such-header.h", d)
  expect_false(missing$ok)
})
