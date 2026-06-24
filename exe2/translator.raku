#!/usr/bin/env raku
use v6;

# משתנים גלובליים — נגישים לכל הפונקציות
my $current-function;
my $label-counter = 0;
my $basename;  # שם הקובץ בלי סיומת, לשימוש בפונקציות

my %base-addresses = (
local    => "LCL",
argument => "ARG",
this     => "THIS",
that     => "THAT"
);

my %dispatch = (
'push'     => &translate-push,
'pop'      => &translate-pop,
'add'      => &translate-add,
'sub'      => &translate-sub,
'neg'      => &translate-neg,
'eq'       => &translate-eq,
'gt'       => &translate-gt,
'lt'       => &translate-lt,
'and'      => &translate-and,
'or'       => &translate-or,
'not'      => &translate-not,
'label'    => &translate-label,
'goto'     => &translate-goto,
'if-goto'  => &translate-if-goto,
'function' => &translate-function,
'call'     => &translate-call,
'return'   => &translate-return,
);

sub translate-push(Str $segment, Str $index) {
    given $segment {
        when 'constant' {
            return [
                "@$index",
                "D=A",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1"
            ];
        }
        when 'local' | 'argument' | 'this' | 'that' {
            my $base = %base-addresses{$segment};
            return [
                "@$index",
                "D=A",
                "@$base",
                "A=M+D",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1"
            ];
        }
        when 'temp' {
            my $addr = 5 + $index.Int;
            return [
                "@$addr",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1"
            ];
        }
        when 'pointer' {
            my $ptr = $index == 0 ?? "THIS" !! "THAT";
            return [
                "@$ptr",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1"
            ];
        }
        when 'static' {
            return [
                "@$basename.$index",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1"
            ];
        }
        default {
            return ["// Unsupported push segment: $segment"];
        }
    }
}

sub translate-pop(Str $segment, Str $index) {
    given $segment {
        when 'local' | 'argument' | 'this' | 'that' {
            my $base = %base-addresses{$segment};
            return [
                "@$index",
                "D=A",
                "@$base",
                "D=M+D",
                "@R13",
                "M=D",
                "@SP",
                "AM=M-1",
                "D=M",
                "@R13",
                "A=M",
                "M=D"
            ];
        }
        when 'temp' {
            my $addr = 5 + $index.Int;
            return [
                "@SP",
                "AM=M-1",
                "D=M",
                "@$addr",
                "M=D"
            ];
        }
        when 'pointer' {
            my $ptr = $index == 0 ?? "THIS" !! "THAT";
            return [
                "@SP",
                "AM=M-1",
                "D=M",
                "@$ptr",
                "M=D"
            ];
        }
        when 'static' {
            return [
                "@SP",
                "AM=M-1",
                "D=M",
                "@$basename.$index",
                "M=D"
            ];
        }
        default {
            return ["// Unsupported pop segment: $segment"];
        }
    }
}

sub binary-op(Str $op) {
    return [
        "@SP",
        "AM=M-1",
        "D=M",
        "A=A-1",
        "$op"
    ];
}

sub unary-op(Str $op) {
    return [
        "@SP",
        "A=M-1",
        "$op"
    ];
}

sub compare-op(Str $jmp) {
    my $label-true = "COMP_TRUE_$label-counter";
    my $label-end = "COMP_END_$label-counter";
    $label-counter++;

    return [
        "@SP",
        "AM=M-1",
        "D=M",
        "A=A-1",
        "D=M-D",
        "\@$label-true",
        "D;$jmp",
        "@SP",
        "A=M-1",
        "M=0",
        "\@$label-end",
        "0;JMP",
        "($label-true)",
        "@SP",
        "A=M-1",
        "M=-1",
        "($label-end)"
    ];
}

sub translate-add() { binary-op("M=M+D") }
sub translate-sub() { binary-op("M=M-D") }
sub translate-and() { binary-op("M=M&D") }
sub translate-or()  { binary-op("M=M|D") }
sub translate-neg() { unary-op("M=-M") }
sub translate-not() { unary-op("M=!M") }
sub translate-eq()  { compare-op("JEQ") }
sub translate-gt()  { compare-op("JGT") }
sub translate-lt()  { compare-op("JLT") }

sub translate-label(Str $label) {
    return ["($current-function\$$label)"];
}

sub translate-goto(Str $label) {
    return [
        "\@$current-function\$$label",
        "0;JMP"
    ];
}

sub translate-if-goto(Str $label) {
    return [
        "@SP",
        "AM=M-1",
        "D=M",
        "\@$current-function\$$label",
        "D;JNE"
    ];
}

sub translate-function(Str $name, Str $nlocals) {
    my $nlocals-int = $nlocals.Int;
    $current-function = $name;
    my @lines = ("($name)");
    @lines.append: flat (
    [
        '@0', 'D=A',
        '@SP', 'A=M',
        'M=0',
        '@SP',
        'M=M+1'
    ] xx $nlocals-int
    );
    return @lines;
}

# --- הוספת translate-call ---

sub translate-call(Str $function-name, Str $nargs) {
    my $return-label = "RETURN_LABEL_" ~ $label-counter++;
    my $nargs-int = $nargs.Int;

    return [
            # push return-address
        "\@$return-label",
        "D=A",
        "@SP",
        "A=M",
        "M=D",
        "@SP",
        "M=M+1",

        # push LCL
        "@LCL",
        "D=M",
        "@SP",
        "A=M",
        "M=D",
        "@SP",
        "M=M+1",

        # push ARG
        "@ARG",
        "D=M",
        "@SP",
        "A=M",
        "M=D",
        "@SP",
        "M=M+1",

        # push THIS
        "@THIS",
        "D=M",
        "@SP",
        "A=M",
        "M=D",
        "@SP",
        "M=M+1",

        # push THAT
        "@THAT",
        "D=M",
        "@SP",
        "A=M",
        "M=D",
        "@SP",
        "M=M+1",

        # ARG = SP - nargs - 5
        "@SP",
        "D=M",
        "@$nargs-int",
        "D=D-A",
        "@5",
        "D=D-A",
        "@ARG",
        "M=D",

        # LCL = SP
        "@SP",
        "D=M",
        "@LCL",
        "M=D",

        # goto function
        "\@$function-name",
        "0;JMP",

        # return label
        "($return-label)"
    ];
}

# --- הוספת translate-return ---

sub translate-return() {
    return [
            # FRAME = LCL (R13)
        "@LCL",
        "D=M",
        "@R13",
        "M=D",

        # RET = *(FRAME - 5) (R14)
        "@5",
        "A=D-A",
        "D=M",
        "@R14",
        "M=D",

        # *ARG = pop()
        "@SP",
        "AM=M-1",
        "D=M",
        "@ARG",
        "A=M",
        "M=D",

        # SP = ARG + 1
        "@ARG",
        "D=M+1",
        "@SP",
        "M=D",

        # THAT = *(FRAME - 1)
        "@R13",
        "AM=M-1",
        "D=M",
        "@THAT",
        "M=D",

        # THIS = *(FRAME - 2)
        "@R13",
        "AM=M-1",
        "D=M",
        "@THIS",
        "M=D",

        # ARG = *(FRAME - 3)
        "@R13",
        "AM=M-1",
        "D=M",
        "@ARG",
        "M=D",

        # LCL = *(FRAME - 4)
        "@R13",
        "AM=M-1",
        "D=M",
        "@LCL",
        "M=D",

        # goto RET
        "@R14",
        "A=M",
        "0;JMP"
    ];
}

sub parse-line(Str $line) {
    my $clean = $line.subst(/'//' .*$/, '', :g);  # מסיר תגובות
    $clean = $clean.trim;                         # מסיר רווחים מההתחלה והסוף
    return () unless $clean.chars;                # שורה ריקה? מדלגים
    return $clean.split(/\s+/);                   # מחזיר את השורה מפוצלת לפי רווחים
}

sub translate-line(@parts) {
    my $cmd = @parts[0];
    if %dispatch{$cmd}:exists {
        return %dispatch{$cmd}(|@parts[1..*]);
    }
    return ["// Unsupported command: $cmd"];
}

sub translate-multiple(@files, Str $outname) {
    my @output;

    if @files.elems > 1 || @files[0].IO.basename.subst(/\.vm$/, "") eq "Sys" {
        @output.append: (
        "// Bootstrap code",
        "@256",
        "D=A",
        "@SP",
        "M=D"
        );
        @output.append: translate-call("Sys.init", "0");
    }

    for @files -> $filename {
        $basename = $filename.IO.basename.subst(/\.vm$/, "");
        $current-function = $basename;

        my @lines = $filename.IO.lines;
        my @parsed = @lines.map({ parse-line($_) }).grep(*.elems);
        for @parsed -> @parts {
            @output.append: translate-line(@parts);
        }
    }

    $outname.IO.spurt: @output.join("\n");
}


sub MAIN(Str $path) {
    my @vm-files;
    my $outname;

    if $path.IO.d {
        # אם נתנו תיקיה, לוקחים את כל קבצי ה-VM שבתוכה
        @vm-files = $path.IO.dir.grep(*.extension eq 'vm').map(*.Str);
        $outname = $path.IO.child($path.IO.basename ~ ".asm").Str;
    }
    elsif $path.IO.f && $path.IO.extension eq 'vm' {
        # קובץ יחיד
        @vm-files = [$path];
        $outname = $path.subst(/\.vm$/, ".asm");
    }
    else {
        die "Invalid input: $path. יש לספק קובץ VM או תיקייה.";
    }

    translate-multiple(@vm-files, $outname);
}
