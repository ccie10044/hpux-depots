#!/usr/bin/sh
# recipes/cscope/editor.sh: the editor of the screen check of the cscope
# recipe. cscope starts the program EDITOR names with a line number and a
# file name (edit.c: execute(editor, editor, plusnum, file, NULL)); this one
# writes what it was given into the file CSCOPE_TEST_OUT names and ends, and
# cscope draws its screen again.
#
# The file is written under another name and renamed, so that the recipe,
# which waits for it, never reads half of it.
if [ -z "$CSCOPE_TEST_OUT" ]; then
  echo "editor.sh: CSCOPE_TEST_OUT is not set" >&2
  exit 1
fi
{
  echo "arguments=$#"
  for a in "$@"; do
    echo "[$a]"
  done
  echo "directory=$(pwd)"
} > "$CSCOPE_TEST_OUT.new"
mv "$CSCOPE_TEST_OUT.new" "$CSCOPE_TEST_OUT"
exit 0
