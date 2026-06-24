# קוראת את הקובץ ומכינה את הטוקנים
sub read_tokens(Str $filename --> Array) {
    my @lines = $filename.IO.lines;
#אחרי השורה הזו, למשתנה @lines יש את כל שורות הקובץ, כשכל שורה היא מחרוזת נפרדת.
    # הדפסת תצוגה מוקדמת של 10 השורות הראשונות בקובץ
    say " Preview of first 10 raw lines from $filename:";
    for @lines.kv -> $index, $line {
        last if $index >= 11;
        say "$index: «$line»";
    }

    # הסרת תגי פתיחה וסגירה של <tokens> אם קיימים
    @lines.shift if @lines[0].trim eq '<tokens>';
    @lines.pop   if @lines[*- 1].trim eq '</tokens>';

    # מנקה תווים בעייתיים, מסיר רווחים מיותרים, מחזיר רשימת טוקנים
    return @lines
            .map({ $_.encode('utf8').decode('utf8', :replace) })
            .grep({ $_.trim ne '' })
            .map(*.trim)
            .Array;
}

# המרת סימני XML (כמו &lt;) לתווים רגילים (כמו <)
sub xml_symbol_to_char(Str $token) {
    if $token ~~ /^ \<symbol\> \s* (.+?) \s* \<\/symbol\> $/ {
        my $sym = ~$0;
        my %xml_to_char = (
        '&lt;'  => '<',
        '&gt;'  => '>',
        '&amp;' => '&',
        );
        return %xml_to_char{$sym} // $sym;
    }
    return $token;
}

# מפרש "term" – ביטוי בסיסי שמופיע כחלק מביטוי מורכב
sub compile_term(@tokens, $i is rw --> Str) {
    my $xml = "<term>\n";
    my $token = @tokens[$i];

    # טיפול בקבועים: מספרים, מחרוזות, או מילים שמורות כמו true/false/null/this
    if $token ~~ /^ '<integerConstant>' / {
        $xml ~= @tokens[$i++] ~ "\n";
    }
    elsif $token ~~ /^ '<stringConstant>' / {
        $xml ~= @tokens[$i++] ~ "\n";
    }
    elsif $token eq '<keyword> true </keyword>' {
        $xml ~= @tokens[$i++] ~ "\n";
    }
    elsif $token eq '<keyword> false </keyword>' {
        $xml ~= @tokens[$i++] ~ "\n";
    }
    elsif $token eq '<keyword> null </keyword>' {
        $xml ~= @tokens[$i++] ~ "\n";
    }
    elsif $token eq '<keyword> this </keyword>' {
        $xml ~= @tokens[$i++] ~ "\n";
    }



    # טיפול במזהה: יכול להיות שם משתנה או קריאה לפונקציה
    elsif $token ~~ /^ '<identifier>' / {
        $xml ~= @tokens[$i++] ~ "\n";

        # גישה למערך: varName [ expression ]
        if @tokens[$i] eq '<symbol> [ </symbol>' {
            $xml ~= @tokens[$i++] ~ "\n";
            $xml ~= compile_expression(@tokens, $i);
            die "Expected ']' in array access" unless @tokens[$i] eq '<symbol> ] </symbol>';
            $xml ~= @tokens[$i++] ~ "\n";
        }

        # קריאה לפונקציה עם נקודה: className.subroutineName(expressionList)
        elsif @tokens[$i] eq '<symbol> . </symbol>' {
            $xml ~= @tokens[$i++] ~ "\n";  # נקודה
            $xml ~= @tokens[$i++] ~ "\n";  # שם תת-שגרה
            die "Expected '(' after subroutine name" unless @tokens[$i] eq '<symbol> ( </symbol>';
            $xml ~= @tokens[$i++] ~ "\n";
            $xml ~= compile_expressionList(@tokens, $i);
            die "Expected ')' after subroutine call" unless @tokens[$i] eq '<symbol> ) </symbol>';
            $xml ~= @tokens[$i++] ~ "\n";
        }

        # קריאה ישירה לפונקציה: subroutineName(expressionList)
        elsif @tokens[$i] eq '<symbol> ( </symbol>' {
            $xml ~= @tokens[$i++] ~ "\n";
            $xml ~= compile_expressionList(@tokens, $i);
            die "Expected ')' after expression list" unless @tokens[$i] eq '<symbol> ) </symbol>';
            $xml ~= @tokens[$i++] ~ "\n";
        }
    }

    # ביטוי בתוך סוגריים – ( expression )
    elsif $token eq '<symbol> ( </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";
        $xml ~= compile_expression(@tokens, $i);
        die "Expected ')' after expression in term" unless @tokens[$i] eq '<symbol> ) </symbol>';
        $xml ~= @tokens[$i++] ~ "\n";
    }

    # אופרטור יונרי: -term או ~term
    elsif $token eq '<symbol> - </symbol>' || $token eq '<symbol> ~ </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";
        $xml ~= compile_term(@tokens, $i);
    }

    # אם אף אחד מהקודמים לא מתאים – זו שגיאה
    else {
        die "Unknown term at token $i: $token";
    }

    $xml ~= "</term>\n";
    return $xml;
}


# מפרש ביטוי (expression)
sub compile_expression(@tokens, $i is rw --> Str) {
    my $xml = "<expression>\n";

    # תרמיל ראשון תמיד קיים
    $xml ~= compile_term(@tokens, $i);

    # טיפול באופרטורים נוספים (כמו +, -, וכו') והאופרנדים שאחריהם
    while xml_symbol_to_char(@tokens[$i]) ~~ /<[+\-*/&|<>=]>/ {
        $xml ~= @tokens[$i++] ~ "\n";  # אופרטור
        $xml ~= compile_term(@tokens, $i);
    }

    $xml ~= "</expression>\n";
    return $xml;
}

# מפרש רשימת ביטויים, מופרדת בפסיקים
sub compile_expressionList(@tokens, $i is rw --> Str) {
    my $xml = "<expressionList>\n";

    # אם אין בכלל ביטויים (מיד סוגריים), נסיים
    if @tokens[$i] eq '<symbol> ) </symbol>' {
        $xml ~= "</expressionList>\n";
        return $xml;
    }

    # ביטוי ראשון
    $xml ~= compile_expression(@tokens, $i);

    # טיפול בביטויים נוספים מופרדים בפסיקים
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n"; # פסיק
        $xml ~= compile_expression(@tokens, $i);
    }

    $xml ~= "</expressionList>\n";
    return $xml;
}

# מפרש פקודת return
sub compile_return(@tokens, $i is rw --> Str) {
    my $xml = "<returnStatement>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # return

    # אם יש ביטוי אחרי return
    unless @tokens[$i] eq '<symbol> ; </symbol>' {
        $xml ~= compile_expression(@tokens, $i);
    }

    # ודא שיש ;
    die "Expected ';' at end of return" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</returnStatement>\n";
    return $xml;
}

# מפרש פקודת do
sub compile_do(@tokens, $i is rw --> Str) {
    my $xml = "<doStatement>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # do
    $xml ~= @tokens[$i++] ~ "\n";  # שם הפעולה או מחלקה

    # אם יש גישה למחלקה אחרת: Class.subroutine
    if @tokens[$i] eq '<symbol> . </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";  # .
        $xml ~= @tokens[$i++] ~ "\n";  # שם הפונקציה
    }

    # פתיחת סוגריים
    die "Expected '(' after do" unless @tokens[$i] eq '<symbol> ( </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # ביטויים שמועברים לפונקציה
    $xml ~= compile_expressionList(@tokens, $i);

    # סגירת סוגריים
    die "Expected ')' after expressionList in do" unless @tokens[$i] eq '<symbol> ) </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # סיום בשְׁמִישֶׁה
    die "Expected ';' after do statement" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</doStatement>\n";
    return $xml;
}

# מפרש פקודת while
sub compile_while(@tokens, $i is rw --> Str) {
    my $xml = "<whileStatement>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # while
    die "Expected '(' after while" unless @tokens[$i] eq '<symbol> ( </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= compile_expression(@tokens, $i);

    die "Expected ')' after condition in while" unless @tokens[$i] eq '<symbol> ) </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # גוף הלולאה
    $xml ~= compile_statements(@tokens, $i);

    die "Expected '}' to close while body" unless @tokens[$i] eq '<symbol> } </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</whileStatement>\n";
    return $xml;
}

# מפרש תנאי if ואופציונלית else
sub compile_if(@tokens, $i is rw --> Str) {
    my $xml = "<ifStatement>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # if
    die "Expected '(' after if" unless @tokens[$i] eq '<symbol> ( </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= compile_expression(@tokens, $i);

    die "Expected ')' after condition in if" unless @tokens[$i] eq '<symbol> ) </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= compile_statements(@tokens, $i);

    die "Expected '}' to close if body" unless @tokens[$i] eq '<symbol> } </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # בדיקה אם יש else
    if @tokens[$i] eq '<keyword> else </keyword>' {
        $xml ~= @tokens[$i++] ~ "\n";
        die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
        $xml ~= @tokens[$i++] ~ "\n";
        $xml ~= compile_statements(@tokens, $i);
        die "Expected '}' to close else body" unless @tokens[$i] eq '<symbol> } </symbol>';
        $xml ~= @tokens[$i++] ~ "\n";
    }

    $xml ~= "</ifStatement>\n";
    return $xml;
}

# הפונקציות הנוספות (כמו compile_let, compile_statements וכו') כבר ממשיכות באותו סגנון – אם תרצי, אמשיך להוסיף הערות גם להן.

# מפרש פקודת let – השמת ערך למשתנה
sub compile_let(@tokens, $i is rw --> Str) {
    my $xml = "<letStatement>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # המילה let
    $xml ~= @tokens[$i++] ~ "\n";  # שם המשתנה

    # אם יש גישה לאיבר במערך – varName [ expression ]
    if @tokens[$i] eq '<symbol> [ </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";
        $xml ~= compile_expression(@tokens, $i);
        die "Expected ']' in let array assignment" unless @tokens[$i] eq '<symbol> ] </symbol>';
        $xml ~= @tokens[$i++] ~ "\n";
    }

    # השמת ערך: חובה שתהיה שווה (=)
    die "Expected '=' in let statement" unless @tokens[$i] eq '<symbol> = </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # הביטוי שמושם במשתנה
    $xml ~= compile_expression(@tokens, $i);

    # חובה שתהיה נקודה-פסיק בסיום
    die "Expected ';' at end of let statement" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</letStatement>\n";
    return $xml;
}

# מפרש בלוק של פקודות – let, if, while, do, return
sub compile_statements(@tokens, $i is rw --> Str) {
    my $xml = "<statements>\n";

    loop {
        my $token = @tokens[$i];

        if $token eq '<keyword> let </keyword>' {
            $xml ~= compile_let(@tokens, $i);
        }
        elsif $token eq '<keyword> if </keyword>' {
            $xml ~= compile_if(@tokens, $i);
        }
        elsif $token eq '<keyword> while </keyword>' {
            $xml ~= compile_while(@tokens, $i);
        }
        elsif $token eq '<keyword> do </keyword>' {
            $xml ~= compile_do(@tokens, $i);
        }
        elsif $token eq '<keyword> return </keyword>' {
            $xml ~= compile_return(@tokens, $i);
        }
        else {
            last; # לא פקודה חוקית – עצור
        }
    }

    $xml ~= "</statements>\n";
    return $xml;
}

# מפרש הצהרת משתנים בתוך פונקציה
sub compile_varDec(@tokens, $i is rw --> Str) {
    my $xml = "<varDec>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # var
    $xml ~= @tokens[$i++] ~ "\n";  # טיפוס
    $xml ~= @tokens[$i++] ~ "\n";  # שם משתנה

    # עוד משתנים מופרדים בפסיקים
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";  # פסיק
        $xml ~= @tokens[$i++] ~ "\n";  # שם משתנה נוסף
    }

    # חייבים לסיים בנקודה-פסיק
    die "Expected ';' in varDec at token $i" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</varDec>\n";
    return $xml;
}

# מפרש גוף של פונקציה
sub compile_subroutineBody(@tokens, $i is rw --> Str) {
    my $xml = "<subroutineBody>\n";

    # סוגריים מסולסלים פותחים
    die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # משתני var בתחילת הגוף
    while @tokens[$i] eq '<keyword> var </keyword>' {
        my $prev_i = $i;
        $xml ~= compile_varDec(@tokens, $i);
        die "No progress in varDec loop in subroutineBody! i=$i" if $i == $prev_i;
    }

    # שאר הפקודות
    $xml ~= compile_statements(@tokens, $i);

    # סוגריים מסולסלים סוגרים
    die "Expected '}' at subroutineBody end at token $i" unless @tokens[$i] eq '<symbol> } </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</subroutineBody>\n";
    return $xml;
}

# מפרש רשימת פרמטרים של פונקציה
sub compile_parameterList(@tokens, $i is rw --> Str) {
    my $xml = "<parameterList>\n";

    # אם אין פרמטרים – סוגר מיידית
    if @tokens[$i] eq '<symbol> ) </symbol>' {
        $xml ~= "</parameterList>\n";
        return $xml;
    }

    # פונקציית עזר לבדיקת טיפוס
    sub is_type(Str $token) {
        return $token.starts-with('<keyword> int </keyword>')
                || $token.starts-with('<keyword> boolean </keyword>')
                || $token.starts-with('<keyword> char </keyword>')
                || ($token.starts-with('<identifier>') && $token.ends-with('</identifier>'));
    }

    # פרמטר ראשון
    die "Unexpected token for parameter type at $i: " ~ @tokens[$i] unless is_type(@tokens[$i]);
    $xml ~= @tokens[$i++] ~ "\n"; # טיפוס

    die "Expected parameter name at token $i" unless @tokens[$i].starts-with('<identifier>');
    $xml ~= @tokens[$i++] ~ "\n"; # שם משתנה

    # פרמטרים נוספים מופרדים בפסיקים
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";  # פסיק

        die "Unexpected token for parameter type after comma at $i: " ~ @tokens[$i] unless is_type(@tokens[$i]);
        $xml ~= @tokens[$i++] ~ "\n";  # טיפוס

        die "Expected parameter name after comma at token $i" unless @tokens[$i].starts-with('<identifier>');
        $xml ~= @tokens[$i++] ~ "\n"; # שם משתנה
    }

    $xml ~= "</parameterList>\n";
    say "DEBUG compile_parameterList end, i=$i";
    return $xml;
}

# מפרש הצהרת תת-שגרה (function / method / constructor)
sub compile_subroutine(@tokens, $i is rw --> Str) {
    my $xml = "<subroutineDec>\n";

    $xml ~= @tokens[$i++] ~ "\n";  # סוג התת-שגרה
    $xml ~= @tokens[$i++] ~ "\n";  # טיפוס החזרה
    $xml ~= @tokens[$i++] ~ "\n";  # שם הפונקציה

    die "Expected '(' at subroutine start at token $i" unless @tokens[$i] eq '<symbol> ( </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= compile_parameterList(@tokens, $i);

    die "Expected ')' at subroutine parameter end at token $i" unless @tokens[$i] eq '<symbol> ) </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= compile_subroutineBody(@tokens, $i);

    $xml ~= "</subroutineDec>\n";
    return $xml;
}

# מפרש הצהרת משתני מחלקה
sub compile_classVarDec(@tokens, $i is rw --> Str) {
    my $xml = "<classVarDec>\n";

    while @tokens[$i] ne '<symbol> ; </symbol>' {
        $xml ~= @tokens[$i++] ~ "\n";
    }
    $xml ~= @tokens[$i++] ~ "\n";  # ;

    $xml ~= "</classVarDec>\n";
    return $xml;
}

# מפרש את המחלקה כולה
sub compile_class(@tokens, $i is rw --> Str) {
    my $xml = "<class>\n";
    # התחלה של מבנה ה־XML עם תגית <class>
    #ואז מתחילים לבדוק אם קיבלנו את הטוקנים לפי הסדר המצופה
    die q[Expected 'class'] unless @tokens[$i] eq '<keyword> class </keyword>';
    $xml ~= @tokens[$i++] ~ "\n";

    die q[Expected class name] unless @tokens[$i] ~~ /^ '<identifier>' /;
    $xml ~= @tokens[$i++] ~ "\n";

    die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    # משתני מחלקה (static או field)
    while @tokens[$i] ~~ /^ '<keyword> ' (static|field) ' </keyword>' / {
        $xml ~= compile_classVarDec(@tokens, $i);
    }

    # פונקציות בתוך המחלקה
    while @tokens[$i] eq '<keyword> constructor </keyword>' ||
            @tokens[$i] eq '<keyword> function </keyword>'    ||
            @tokens[$i] eq '<keyword> method </keyword>' {
        $xml ~= compile_subroutine(@tokens, $i);
    }

    die q[Expected '}'] unless @tokens[$i] eq '<symbol> } </symbol>';
    $xml ~= @tokens[$i++] ~ "\n";

    $xml ~= "</class>\n";
    return $xml;
}

# פונקציה שמקבלת נתיב לקובץ XML, מריצה עליו את הקומפיילר ושומרת את הפלט
sub process_file(Str $filepath) {
    say "Processing file: $filepath";
    my @tokens = read_tokens($filepath);  # קריאת הטוקנים מהקובץ
    my $i = 0;
    say "First token: «", @tokens[0], "»";  # הדפסת הטוקן הראשון לבדיקה

    my $result = compile_class(@tokens, $i);  # קומפילציה של כל המחלקה

    my $output-file = $filepath.subst('T.xml', '.xml');
    # שם הקובץ החדש עם הפלט
    $output-file.IO.spurt($result);  # כתיבה לקובץ

    say "Parsed and saved to '$output-file'";  # הודעה שסיימנו
}


# פונקציית MAIN – נקודת ההתחלה של התוכנית (כמו main ב-C)
sub MAIN(Str $path) {
    my $p = $path.IO;

    # אם הנתיב הוא תיקייה – נריץ על כל קובצי ה-XML שבה
    if $p.d {
        for $p.dir -> $file {
            next unless $file.basename.lc ~~ /\.xml$/;
            process_file($file.Str);
        }
    }

    # אם הנתיב הוא קובץ יחיד – נריץ עליו
    elsif $p.f {
        process_file($path);
    }

    # אם הנתיב לא קיים – שגיאה
    else {
        die "Error: Path '$path' is not a valid file or directory";
    }
}

