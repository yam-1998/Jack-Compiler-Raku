#!/usr/bin/env raku
use v6;

# רשימת מילים שמורות בשפת Jack
my @keywords = <class constructor function method field static var int char boolean void true false null this let do if else while return>;

# רשימת כל הסימבולים האפשריים בשפת Jack
my @symbols  = <{ } ( ) [ ] . , ; + - * / & | < > = ~>;

# פונקציית tokenize – מפרקת את השרשרת ומחזירה טוקנים
sub tokenize(Str $code) {
    my @tokens;         # כאן נאסוף את כל הטוקנים
    my $i = 0;          # אינדקס למיקום בתווים

    while $i < $code.chars {
        my $c = $code.substr($i,1);

        # -- טיפול ברווחים --
        if $c ~~ /\s/ {
            $i++;
            next;
        }

        # -- טיפול בסימבולים ב־XML --
        if $c eq '<' {
            @tokens.push: "<symbol> &lt; </symbol>";
            $i++;
            next;
        }
        elsif $c eq '>' {
            @tokens.push: "<symbol> &gt; </symbol>";
            $i++;
            next;
        }
        elsif $c eq '&' {
            @tokens.push: "<symbol> &amp; </symbol>";
            $i++;
            next;
        }

        # -- stringConstant --
        if $c eq '"' {
            my $start = ++$i;
            while $i < $code.chars && $code.substr($i,1) ne '"' {
                $i++;
            }
            my $val = $code.substr($start, $i - $start);
            @tokens.push: "<stringConstant> $val </stringConstant>";
            $i++;
            next;
        }

        # -- integerConstant --
        if $c ~~ /\d/ {
            my $start = $i;
            while $i < $code.chars && $code.substr($i,1) ~~ /\d/ {
                $i++;
            }
            my $val = $code.substr($start, $i - $start);
            @tokens.push: "<integerConstant> $val </integerConstant>";
            next;
        }

        # -- סימבול או התחלת הערה --
        if $c (elem) @symbols {
            if $c eq '/' {
                my $next = $i + 1 < $code.chars ?? $code.substr($i+1,1) !! '';

                if $next eq '/' {
                    $i += 2;
                    while $i < $code.chars && $code.substr($i,1) ne "\n" {
                        $i++;
                    }
                    next;
                }
                elsif $next eq '*' {
                    $i += 2;
                    while $i + 1 < $code.chars && $code.substr($i,2) ne '*/' {
                        $i++;
                    }
                    $i += 2;
                    next;
                }

                @tokens.push: "<symbol> / </symbol>";
                $i++;
                next;
            }

            # סימבול רגיל חוץ מ־<, >, &, /
            @tokens.push: "<symbol> $c </symbol>";
            $i++;
            next;
        }

        # -- מזהה או מילה שמורה --
        if $c ~~ /<[A..Za..z _]>/ {
            my $start = $i;
            while $i < $code.chars && $code.substr($i,1) ~~ /<[A..Za..z 0..9 _]>/ {
                $i++;
            }
            my $val = $code.substr($start, $i - $start);
            if $val (elem) @keywords {
                @tokens.push: "<keyword> $val </keyword>";
            }
            else {
                @tokens.push: "<identifier> $val </identifier>";
            }
            next;
        }

        # -- תו לא מזוהה: דילוג --
        $i++;
    }

    return @tokens;
}

# פונקציה שמייצרת את קובץ ה‑XML מתוך הטוקנים
sub write-xml(Str $path, @tokens) {
    spurt $path, "<tokens>\n" ~ @tokens.join("\n") ~ "\n</tokens>\n";
}

sub MAIN(Str $path) {
    my $io = $path.IO;

    # אם הנתיב הוא קובץ .jack
    if $io.f && $io.extension.lc eq 'jack' {
        my $code = $io.slurp;
        my @tokens = tokenize($code);

        my $outfile = $io.basename.subst(/\.jack$/, 'Done.xml');
        my $outpath = $io.dirname.IO.child($outfile);
        write-xml($outpath.Str, @tokens);

        say "✔ Created (file): $outpath";
    }

    # אם הנתיב הוא תיקייה
    elsif $io.d {
        for $io.dir -> $file {
            next unless $file.extension.lc eq 'jack';

            my $code = $file.slurp;
            my @tokens = tokenize($code);

            my $outfile = $file.basename.subst(/\.jack$/, 'T.xml');
            my $outpath = $file.IO.dirname.IO.child($outfile);
            write-xml($outpath.Str, @tokens);

            say "✔ Created (dir): $outpath";
        }
    }

    # אחרת – שגיאה
    else {
        die "✘ Invalid file or directory: $path";
    }
}
