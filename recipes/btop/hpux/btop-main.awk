# Two HP-UX additions to src/btop.cpp: where the depot keeps the themes, and
# a UTF-8 locale for a login that sets no LANG.
index($0, "//? If relative path failed, check two most common absolute paths") {
	print "#ifdef __hpux"
	print "\t//? The depot installs under /opt/btop, and 11.11 cannot tell a program its own path"
	print "\tif (Theme::theme_dir.empty() and fs::is_directory(fs::path(\"/opt/btop/share/btop/themes\"))"
	print "\tand access(\"/opt/btop/share/btop/themes\", R_OK) != -1) {"
	print "\t\tTheme::theme_dir = fs::path(\"/opt/btop/share/btop/themes\");"
	print "\t}"
	print "#endif"
}
index($0, "if (found.empty() and cli.force_utf) {") {
	print "\t#ifdef __hpux"
	print "\t\t//? HP-UX names its UTF-8 locales <language>.utf8, and a stock login sets no LANG"
	print "\t\tif (found.empty()) {"
	print "\t\t\tfor (const auto loc : {\"C.utf8\", \"univ.utf8\"}) {"
	print "\t\t\t\tif (std::setlocale(LC_ALL, loc) != nullptr) {"
	print "\t\t\t\t\tfound = loc;"
	print "\t\t\t\t\tbreak;"
	print "\t\t\t\t}"
	print "\t\t\t}"
	print "\t\t}"
	print "\t#endif"
}
{ print }
