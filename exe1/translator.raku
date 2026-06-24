# משתנה גלובלי לספירת label-ים ייחודיים
my $label-counter = 0;

sub unique-label(Str $base) {
    $label-counter++;
    return "$base$label-counter";
}

sub translate-push-constant(Int $x) {
    return [
        "\@$x",
        "D=A",
        "@SP",
        "A=M",
        "M=D",
        "@SP",
        "M=M+1",
    ];
}

# תרגום פקודות push
sub translate-push(Str $segment, Int $i) {
    given $segment {
        when 'constant' {
            return translate-push-constant($i);
        }
        when 'local'|'argument'|'this'|'that' {
            my %base = (
            local    => 'LCL',
            argument => 'ARG',
            this     => 'THIS',
            that     => 'THAT',
            );
            return [
                "\@$i",
                "D=A",
                "\@{ %base{$segment} }",
                "A=M+D",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1",
            ];
        }
        when 'temp' {
            return [
                "\@{ 5 + $i }",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1",
            ];
        }
        when 'pointer' {
            my $addr = $i == 0 ?? 'THIS' !! 'THAT';
            return [
                "\@{ $addr }",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1",
            ];
        }
        when 'static' {
            return [
                "\@Static.$i",
                "D=M",
                "@SP",
                "A=M",
                "M=D",
                "@SP",
                "M=M+1",
            ];
        }
        default {
            die "שגיאה: סגמנט push לא נתמך: $segment";
        }
    }
}

# תרגום פקודות pop
sub translate-pop(Str $segment, Int $i) {
    given $segment {
        when 'local'|'argument'|'this'|'that' {
            my %base = (
            local    => 'LCL',
            argument => 'ARG',
            this     => 'THIS',
            that     => 'THAT',
            );
            return [
                "\@$i",
                "D=A",
                "\@{ %base{$segment} }",
                "D=M+D",
                "@R13",
                "M=D",
                "@SP",
                "AM=M-1",
                "D=M",
                "@R13",
                "A=M",
                "M=D",
            ];
        }
        when 'temp' {
            return [
                "@SP",
                "AM=M-1",
                "D=M",
                "\@{ 5 + $i }",
                "M=D",
            ];
        }
        when 'pointer' {
            my $addr = $i == 0 ?? 'THIS' !! 'THAT';
            return [
                "@SP",
                "AM=M-1",
                "D=M",
                "\@$addr",
                "M=D",
            ];
        }
        when 'static' {
            return [
                "@SP",
                "AM=M-1",
                "D=M",
                "\@Static.$i",
                "M=D",
            ];
        }
        default {
            die "שגיאה: סגמנט pop לא נתמך: $segment";
        }
    }
}
sub translate-neg() {
    return [
        "@SP",
        "A=M-1",
        "M=-M",
    ];
}

sub translate-add() {
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "M=D+M",
        "@SP",
        "M=M-1",
    ];
}

sub translate-sub() {
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "M=M-D",
        "@SP",
        "M=M-1",
    ];
}

sub translate-eq() {
    my $label-true = unique-label("IF_TRUE");
    my $label-false = unique-label("IF_FALSE");
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "D=D-M",
        "\@$label-true",
        "D;JEQ",
        "D=0",
        "@SP",
        "A=M-1",
        "A=A-1",
        "M=D",
        "\@$label-false",
        "0;JMP",
        "($label-true)",
        "D=-1",
        "@SP",
        "A=M-1",
        "A=A-1",
        "M=D",
        "($label-false)",
        "@SP",
        "M=M-1",
    ];
}

sub translate-gt() {
    my $label-true = unique-label("IF_TRUE");
    my $label-false = unique-label("IF_FALSE");
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "D=M-D",
        "\@$label-true",
        "D;JGT",
        "D=0",
        "@SP",
        "A=M-1",
        "A=A-1",
        "M=D",
        "\@$label-false",
        "0;JMP",
        "($label-true)",
        "D=-1",
        "@SP",
        "A=M-1",
        "A=A-1",
        "M=D",
        "($label-false)",
        "@SP",
        "M=M-1",
    ];
}

sub translate-lt() {
    my $label-true = unique-label("IF_TRUE");
    my $label-false = unique-label("IF_FALSE");
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "D=M-D",
        "\@$label-true",
        "D;JLT",
        "D=0",
        "@SP",
        "A=M-1",
        "A=A-1",
        "M=D",
        "\@$label-false",
        "0;JMP",
        "($label-true)",
        "D=-1",
        "@SP",
        "A=M-1",
        "A=A-1",
        "M=D",
        "($label-false)",
        "@SP",
        "M=M-1",
    ];
}

sub translate-and() {
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "M=D&M",
        "@SP",
        "M=M-1",
    ];
}

sub translate-or() {
    return [
        "@SP",
        "A=M-1",
        "D=M",
        "A=A-1",
        "M=D|M",
        "@SP",
        "M=M-1",
    ];
}

sub translate-not() {
    return [
        "@SP",
        "A=M-1",
        "M=!M",
    ];
}

sub translate-vm-file(Str $file-name) {
    my $vm-code = slurp $file-name;
    my @hack-code = (
    "@256",
    "D=A",
    "@SP",
    "M=D"
    );


    for $vm-code.lines -> $line {
        my $trimmed_line = $line.trim;
        next if $trimmed_line.starts-with('#') || $trimmed_line eq '';

        my @words = $trimmed_line.words;

        if @words[0] eq 'push' && @words[1] eq 'constant' {
            @hack-code.append(translate-push-constant(@words[2].Int));
        }
        elsif @words[0] eq 'push' {
            @hack-code.append(translate-push(@words[1], @words[2].Int));
        }
        elsif @words[0] eq 'pop' {
            @hack-code.append(translate-pop(@words[1], @words[2].Int));
        }
        elsif $trimmed_line eq 'add' {
            @hack-code.append(translate-add());
        }
        elsif $trimmed_line eq 'sub' {
            @hack-code.append(translate-sub());
        }
        elsif $trimmed_line eq 'eq' {
            @hack-code.append(translate-eq());
        }
        elsif $trimmed_line eq 'gt' {
            @hack-code.append(translate-gt());
        }
        elsif $trimmed_line eq 'lt' {
            @hack-code.append(translate-lt());
        }
        elsif $trimmed_line eq 'and' {
            @hack-code.append(translate-and());
        }
        elsif $trimmed_line eq 'or' {
            @hack-code.append(translate-or());
        }
        elsif $trimmed_line eq 'not' {
            @hack-code.append(translate-not());
        }
        elsif $trimmed_line eq 'neg' {
            @hack-code.append(translate-neg());
        }

    }

    my $asm-file = $file-name.subst(/\.vm$/, '') ~ '.asm';
    spurt $asm-file, @hack-code.join("\n");
}

# קריאה דרך שורת הפקודה
my $file = @*ARGS[0];
if !$file.defined {
    say "שגיאה: יש להזין נתיב לקובץ .vm כפרמטר!";
    exit;
}

translate-vm-file($file);
