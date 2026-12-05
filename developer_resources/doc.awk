#!/usr/bin/awk -f
################################################################################
# <START METADATA>
# @file_name: doc.awk
# @version: 1.0.125
# @description: automated documentation
# @project_name: vstacklet
#
# @save_tasks:
#  automated_versioning: true
#  automated_documentation: false
#
# @author: Jason Matthews (JMSolo)
# @author_contact: https://github.com/JMSDOnline/vstacklet
#
# @license: MIT License (Included in LICENSE)
# Copyright (C) 2016-2022, Jason Matthews
# All rights reserved.
# <END METADATA>
################################################################################

BEGIN {
    styles["empty", "from"] = ".*"
    styles["empty", "to"] = ""
    styles["h1", "from"] = ".*"
    styles["h1", "to"] = "# &"
    styles["h2", "from"] = ".*"
    styles["h2", "to"] = "## &"
    styles["h3", "from"] = ".*"
    styles["h3", "to"] = "### &"
    styles["h4", "from"] = ".*"
    styles["h4", "to"] = "#### &"
    styles["h5", "from"] = ".*"
    styles["h5", "to"] = "##### &"
	styles["hr", "from"] = ".*"
	styles["hr", "to"] = "---"
    styles["code", "from"] = ".*"
    styles["code", "to"] = "```&"
    styles["/code", "to"] = "```"
    styles["argN", "from"] = "^(\\$[0-9]) (\\S+)"
    styles["argN", "to"] = "**\\1** (\\2):"
    styles["arg@", "from"] = "^\\$@ (\\S+)"
    styles["arg@", "to"] = "**...** (\\1):"
	styles["optionN", "from"] = "^(\\$[0-9]) (\\S+)"
    styles["optionN", "to"] = "**\\1** (\\2):"
    styles["option@", "from"] = "^\\$@ (\\S+)"
    styles["option@", "to"] = "**...** (\\1):"
	styles["paramN", "from"] = "^(\\$[0-9]) (\\S+)"
    styles["paramN", "to"] = "**\\1** (\\2):"
    styles["param@", "from"] = "^\\$@ (\\S+)"
    styles["param@", "to"] = "**...** (\\1):"
    styles["li", "from"] = ".*"
    styles["li", "to"] = "- &"
    styles["i", "from"] = ".*"
    styles["i", "to"] = "*&*"
    styles["anchor", "from"] = ".*"
    styles["anchor", "to"] = "[&](#&)"
    styles["exitcode", "from"] = "([>!]?[0-9]{1,3}) (.*)"
    styles["exitcode", "to"] = "**\\1**: \\2"
    output_format["readme", "h1"] = "h1"
    output_format["readme", "h2"] = "h2"
    output_format["readme", "h3"] = "h3"
    output_format["readme", "h4"] = "h4"
    output_format["readme", "h5"] = "h5"
}

function render(type, text) {
    if((style,type) in output_format){
        type = output_format[style,type]
    }
    return gensub( \
        styles[type, "from"],
        styles[type, "to"],
        "g",
        text \
    )
}

function reset() {
    has_example = 0
    has_args = 0
	has_options = 0
	has_params = 0
    has_exitcode = 0
    has_stdout = 0
	has_break = 0

	content_brief = ""
    content_desc = ""
    content_example  = ""
    content_args = ""
	content_options = ""
	content_params = ""
    content_exitcode = ""
    content_seealso = ""
    content_stdout = ""
	content_break = ""
}

/^[[:space:]]*# @name:/ {
    doc_name = $3
    sub(/\(\)$/, "", doc_name)
}

/^[[:space:]]*# @internal/ {
    is_internal = 1
}

/^[[:space:]]*# @file_name/ {
    sub(/^[[:space:]]*# @file_name: /, "")
    filedoc = render("h1", $0) " - "
}

/^[[:space:]]*# @version/ {
    sub(/^[[:space:]]*# @version: /, "")
    filedoc = filedoc "v"$0 "\n"
}

#/^[[:space:]]*# @brief/ {
#    sub(/^[[:space:]]*# @brief:/, "")
#    sub(/^[[:space:]]*# /, "")
#    sub(/^[[:space:]]*#$/, "")
#    filedoc = filedoc "\n" $0 "\n"
#}

/^[[:space:]]*# @brief:/ {
    in_brief = 1

    reset()

    docblock = ""
}

in_brief {
    if (/^[^[[:space:]]*#]|^[[:space:]]*# @[^b]|^[[:space:]]*[^#]/) {
        if (!match(content_brief, /\n$/)) {
            content_brief = content_brief "\n"
        }
        # the brief is in the page's title block already; it is no function's documentation
        content_brief = ""
        in_brief = 0
    } else {
        sub(/^[[:space:]]*# @brief: /, "\n""---""\n""\n")
        sub(/^[[:space:]]*# /, "")
        sub(/^[[:space:]]*#$/, "\n""---""\n")
		filedoc = filedoc "\n" $0
        content_brief = content_brief "\n" $0
    }
}


/^[[:space:]]*# @description:/ {
    in_description = 1
    in_example = 0
    desc_par = 1
    desc_fence = 0

    reset()

    docblock = ""
}

in_description {
    # a separator line of two or more # ends the description, as a tag or code does; a lone # stays a blank line in it
    if (/^[^[[:space:]]*#]|^[[:space:]]*# @[^d]|^[[:space:]]*[^#]|^[[:space:]]*##+[[:space:]]*$/) {
        if (!match(content_desc, /\n$/)) {
            content_desc = content_desc "\n"
        }
        in_description = 0
    } else {
        sub(/^[[:space:]]*# @description: /, "")
        sub(/^[[:space:]]*# /, "")
        sub(/^[[:space:]]*#$/, "")

        # a wrapped description is one paragraph in the page: its lines are joined; a lone # starts a new paragraph and a list item its own line
        if ($0 ~ /^[[:space:]]*```/ || desc_fence) {
            # a code fence and the lines inside it keep their own lines
            if ($0 ~ /^[[:space:]]*```/) {
                desc_fence = !desc_fence
            }
            content_desc = content_desc "\n" $0
            desc_par = !desc_fence
        } else if ($0 == "") {
            content_desc = content_desc "\n"
            desc_par = 1
        } else if (desc_par || $0 ~ /^[[:space:]]*([-*]|[0-9]{1,2}\.) / || $0 ~ /^[[:space:]]*(\||#+ )/) {
            content_desc = content_desc "\n" $0
            # a table row or a heading keeps its own line, and the next line starts its own too
            desc_par = ($0 ~ /^[[:space:]]*(\||#+ )/)
        } else {
            sub(/^[[:space:]]+/, "")
            content_desc = content_desc " " $0
        }
    }
}

in_example {
    #if (! /^[[:space:]]*# [ ]{3}/) {
	if (/^[^[[:space:]]*#]|^[[:space:]]*# @[^example]|^[[:space:]]*[^#]|^[[:space:]]*# [ ]{3}/) {
		if (!match(content_example, /\n$/)) {
            content_example = content_example "\n" render("/code") "\n"
        }
        in_example = 0
    } else {
        sub(/^[[:space:]]*# @example:/, "")
		sub(/^[[:space:]]*#/, "")
        sub(/^[[:space:]]*#$/, "")
		sub(/#$/, "")
		sub(/#/, "")

        content_example = content_example "\n" $0
    }
}

/^[[:space:]]*# @example/ {
    in_example = 1
    content_example = content_example "\n" render("h4", "examples:") "\n"
	sub(/^[[:space:]]*# @example:/, "")
	sub(/^[[:space:]]*# /, "")
	sub(/^[[:space:]]*#$/, "")
	sub(/^*#/, "")
    content_example = content_example "\n" render("code", "\n"$0, "bash")
}

/^[[:space:]]*# @arg/ {
    if (!has_args) {
        has_args = 1

        content_args = content_args "\n" render("h4", "arguments:") "\n\n"
    }

    sub(/^[[:space:]]*# @arg:/, "")
    $0 = render("argN", $0)
    $0 = render("arg@", $0)
    content_args = content_args render("li", $0) "\n"
}

/^[[:space:]]*# @noargs/ {
    content_args = content_args "\n" render("i", "function has no arguments") "\n"
}

/^[[:space:]]*# @option/ {
	if (!has_options) {
		has_options = 1

		content_options = content_options "\n" render("h4", "options:") "\n\n"
	}

	sub(/^[[:space:]]*# @option:/, "")
	$0 = render("optionN", $0)
	$0 = render("option@", $0)
	content_options = content_options render("li", $0) "\n"
}

/^[[:space:]]*# @nooptions/ {
	content_options = content_options "\n" render("i", "function has no options") "\n"
}

/^[[:space:]]*# @param/ {
	if (!has_params) {
		has_params = 1

		content_params = content_params "\n" render("h4", "parameters:") "\n\n"
	}

	sub(/^[[:space:]]*# @param:/, "")
	$0 = render("paramN", $0)
	$0 = render("param@", $0)
	content_params = content_params render("li", $0) "\n"
}

/^[[:space:]]*# @noparams/ {
    content_params = content_params "\n" render("i", "function has no parameters") "\n"
}

/^[[:space:]]*# @return_code/ {
    if (!has_exitcode) {
        has_exitcode = 1

        content_exitcode = content_exitcode "\n" render("h4", "return codes:") "\n\n"
    }

    sub(/^[[:space:]]*# @return_code: /, "")

    $0 = render("returncode", $0)

    content_exitcode = content_exitcode render("li", $0) "\n"
}

/^[[:space:]]*# @stdout/ {
    has_stdout = 1
    sub(/^[[:space:]]*# @stdout /, "")
    content_stdout = content_stdout "\n" render("h4", "stdout")
    content_stdout = content_stdout "\n\n" render("li", $0) "\n"
}

/^[[:space:]]*# @break/ {
    has_break = 1
    sub(/^[[:space:]]*# @break/, "")
    content_break = content_break "\n" render("hr", $0) "\n"
}

{
    docblock = content_brief content_desc content_options content_args content_params content_exitcode content_stdout content_example content_seealso content_break
}

/^[ \t]*(function([ \t])+)?([a-zA-Z0-9_:-]+)([ \t]*)(\(([ \t]*)\))?[ \t]*\{/ && docblock != "" && !in_example {
    if (is_internal) {
        is_internal = 0
    } else {
        # the name up to its first space or (, so a function written without () is named as one written with them
        func_name = gensub(/^[ \t]*(function[ \t]+)?([a-zA-Z0-9_:-]+).*/, "\\2()", 1)
        # a block documents the function right below it: one whose @name names another function is reported, and doc.awk exits 2
        if (doc_name != "" && doc_name "()" != func_name) {
            print "doc.awk: the block for " doc_name " sits above " func_name "; move it above its own function" > "/dev/stderr"
            doc_bad = 1
        }
        doc = doc "\n" render("h3", func_name) "\n" docblock
    }

    docblock = ""
    reset()
}

# every function line ends the @name a block gave, whether or not the block printed anything
/^[ \t]*(function([ \t])+)?([a-zA-Z0-9_:-]+)([ \t]*)(\(([ \t]*)\))?[ \t]*\{/ && !in_example {
    doc_name = ""
}

END {
    if (filedoc != "") {
        print filedoc "\n"
    }
    print doc "\n"
    if (doc_bad) {
        exit 2
    }
}