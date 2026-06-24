use lib '.';
use VMwriter;
use SymbolTable;
my $CURRENT_CLASS = "";


# פונקציה שמוציאה את הטקסט הנקי מתוך טוקן מסוג keyword או identifier
# אם הפורמט לא תואם, מחזירה את הטקסט המקורי כפי שהוא
sub extract_token_text(Str $token --> Str) {
    my $trimmed = $token.trim;

    if $trimmed ~~ m/^ \<keyword\> \s* (.+?) \s* \<\/keyword\> $/ {
        return ~$0;
    }
    elsif $trimmed ~~ m/^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/ {
        return ~$0;
    }
    else {
        note "DEBUG: extract_token_text קיבל טוקן שאינו keyword או identifier: $token";
        return $token;  # מחזיר את הטקסט כמו שהוא במקום לקרוס
    }
}


# מוציא את הטקסט מתוך טוקן מסוג <identifier>#
sub extract_identifier(Str $token --> Str) {
    # הורדת רווחים מיותרים
    my $trimmed = $token.trim;
    if $trimmed ~~ m/^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/ {
        return ~$0;
    }
    else {
        die "Invalid identifier token: $token";
    }
}


# ממירה את סוג המשתנה (kind) כפי שהוא מופיע בטבלת הסמלים — לשם הסגמנט המתאים בקוד VM
sub var_kind_to_segment(Str $kind --> Str) {
    given $kind {
        when 'static'   { 'static' }     # משתנה סטטי נשמר בסגמנט static
        when 'field'    { 'this' }       # משתנה מסוג field שייך לאובייקט הנוכחי ונשמר בסגמנט this
        when 'var'      { 'local' }      # משתנה מקומי בתת-שגרה נשמר בסגמנט local
        when 'argument' { 'argument' }   # פרמטר של פונקציה נשמר בסגמנט argument
        default         { die "Unknown kind: $kind" }  # אם התקבל סוג לא מוכר — זרוק שגיאה
    }
}


# קוראת את הקובץ ומכינה את הטוקנים
sub read_tokens(Str $filename --> Array) {
    my @lines = $filename.IO.lines;
    #אחרי השורה הזו, למשתנה @lines יש את כל שורות הקובץ, כשכל שורה היא מחרוזת נפרדת.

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
# פונקציה שמתרגמת "term" (גורם בביטוי) ל־VM, לפי הדקדוק של שפת Jack
sub compile_term(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    my $token = @tokens[$i];

    # טיפול בקבועים: מספרים שלמים
    if $token ~~ /^ '<integerConstant>' / {
        # חילוץ הערך מתוך טוקן מסוג <integerConstant>
        my $value = $token ~~ /^ \<integerConstant\> \s* (\d+) \s* \<\/integerConstant\> $/ ?? ~$0 !! die "Invalid integerConstant: $token";
        $vm.write_push("constant", +$value);  # דחיפת הערך למחסנית
        $i++;
    }
    # טיפול בקבועי מחרוזת
    elsif $token ~~ /^ '<stringConstant>' / {
        # חילוץ הטקסט של המחרוזת
        my $string = $token ~~ /^ \<stringConstant\> \s* (.+) \s* \<\/stringConstant\> $/ ?? ~$0 !! die "Invalid stringConstant: $token";
        $i++;
        $string = $string.trim;
        $string ~= " " if $token.contains(' ');  # הוספת רווח אם היה במקור

        # בניית מחרוזת באמצעות קריאות ל־String.new ו־String.appendChar
        $vm.write_push("constant", $string.chars);  # מספר התווים
        $vm.write_call("String.new", 1);
        for $string.comb -> $char {
            $vm.write_push("constant", $char.ord);       # קוד ASCII של התו
            $vm.write_call("String.appendChar", 2);
        }
    }
    # מילות מפתח קבועות: true
    elsif $token eq '<keyword> true </keyword>' {
        $vm.write_push("constant", 1);
        $vm.write_arithmetic("neg");  # true מיוצג כ־-1
        $i++;
    }
    # מילות מפתח קבועות: false, null
    elsif $token eq '<keyword> false </keyword>' || $token eq '<keyword> null </keyword>' {
        $vm.write_push("constant", 0);  # מיוצגות כ־0
        $i++;
    }
    # מילת מפתח this
    elsif $token eq '<keyword> this </keyword>' {
        $vm.write_push("pointer", 0);  # this מצביע על pointer 0
        $i++;
    }

    # טיפול במזהה (identifier): משתנה, מערך, או קריאה לפונקציה
    elsif $token ~~ /^ '<identifier>' / {
        my $name = $token ~~ /^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/ ?? ~$0 !! die "Invalid identifier: $token";
        my $next = @tokens[$i + 1] // '';

        # ודא שהמזהה קיים בטבלת הסמלים אם זה לא קריאה לפונקציה
        if $next ne '<symbol> . </symbol>' && $next ne '<symbol> ( </symbol>' {
            die "Undefined identifier '$name' at token $i" unless $symbol-table.has($name);
        }

        # גישה למערך: varName[expression]
        if @tokens[$i + 1] eq '<symbol> [ </symbol>' {
            my $kind = $symbol-table.kind_of($name);
            my $index = $symbol-table.index_of($name);
            $vm.write_push(var_kind_to_segment($kind), $index);  # דחיפת כתובת הבסיס

            $i += 2;  # דילוג על varName ו־[

            compile_expression(@tokens, $i, $symbol-table, $vm);  # חישוב האינדקס

            die "Expected ']' in array access" unless @tokens[$i] eq '<symbol> ] </symbol>';
            $i++;

            $vm.write_arithmetic("add");     # חיבור הבסיס עם האינדקס
            $vm.write_pop("pointer", 1);     # that = הכתובת שחישבנו
            $vm.write_push("that", 0);       # דחיפת הערך שנמצא שם
        }
        # קריאה לפונקציה עם נקודה: className.subroutineName(...)
        elsif @tokens[$i + 1] eq '<symbol> . </symbol>' {
            my $name1 = $name;
            $i += 2;  # דילוג על שם ואחריו נקודה
            my $name2_token = @tokens[$i++];
            my $name2 = $name2_token ~~ /^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/ ?? ~$0 !! die "Invalid identifier: $name2_token";

            die "Expected '(' after subroutine name" unless @tokens[$i] eq '<symbol> ( </symbol>';
            $i++;

            my $n_args = 0;

            # קריאה לפונקציה של אובייקט
            if $symbol-table.kind_of($name1):exists {
                my $object_type = $symbol-table.type_of($name1);
                $vm.write_push($symbol-table.segment_of($name1), $symbol-table.index_of($name1));
                $n_args = 1;
                my $count = compile_expressionList(@tokens, $i, $symbol-table, $vm);
                $n_args += $count;
                die "Expected ')' after expression list" unless @tokens[$i] eq '<symbol> ) </symbol>';
                $i++;
                $vm.write_call("$object_type.$name2", $n_args);
            }
            # קריאה סטטית למחלקה
            else {
                my $count = compile_expressionList(@tokens, $i, $symbol-table, $vm);
                $n_args += $count;
                die "Expected ')' after expression list" unless @tokens[$i] eq '<symbol> ) </symbol>';
                $i++;
                $vm.write_call("$name1.$name2", $n_args);
            }
        }
        # קריאה מקומית לתת-שגרה (פונקציה באותה מחלקה)
        elsif @tokens[$i + 1] eq '<symbol> ( </symbol>' {
            my $func_name = $CURRENT_CLASS ~ "." ~ $name;
            $i += 2;  # דילוג על שם הפונקציה ו־(
            $vm.write_push("pointer", 0);  # this נשלח כפרמטר ראשון
            my $count = compile_expressionList(@tokens, $i, $symbol-table, $vm);
            die "Expected ')' after expression list" unless @tokens[$i] eq '<symbol> ) </symbol>';
            $i++;
            $vm.write_call($func_name, $count + 1);
        }
        else {
            # גישה רגילה למשתנה
            my $kind = $symbol-table.kind_of($name);
            my $index = $symbol-table.index_of($name);
            $vm.write_push(var_kind_to_segment($kind), $index);
            $i++;
        }
    }

    # ביטוי תחום בסוגריים: ( expression )
    elsif $token eq '<symbol> ( </symbol>' {
        $i++;
        compile_expression(@tokens, $i, $symbol-table, $vm);
        $i++;  # דילוג על ')'
    }

    # אופרטור יונרי: -term או ~term
    elsif $token eq '<symbol> - </symbol>' || $token eq '<symbol> ~ </symbol>' {
        my $unary_op = $token eq '<symbol> - </symbol>' ?? 'neg' !! 'not';
        $i++;
        compile_term(@tokens, $i, $symbol-table, $vm);  # רקורסיה ל־term הבא
        $vm.write_arithmetic($unary_op);  # הפעלת האופרטור
    }

    else {
        die "Unknown term at token $i: $token";  # לא זיהה את סוג ה־term
    }
}
# פונקציה שמתרגמת ביטוי שלם (expression) ל־VM
# ביטוי = רצף של terms ואופרטורים (למשל: x + y * 2)
sub compile_expression(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # תחילה קמפל את ה־term הראשון
    compile_term(@tokens, $i, $symbol-table, $vm);

    # לולאה שמטפלת ברצף של אופרטור ו־term:
    # term op term op term ...
    while xml_symbol_to_char(@tokens[$i]) ~~ any("+", "-", "*", "/", "&", "|", "<", ">", "=") {
        # שליפת האופרטור הבא
        my $op_token = @tokens[$i++];
        my $op = xml_symbol_to_char($op_token);

        # קומפילציה ל־term הבא לאחר האופרטור
        compile_term(@tokens, $i, $symbol-table, $vm);

        # תרגום האופרטור לפקודת VM המתאימה
        # לפי ההגדרות של Jack Virtual Machine
        given $op {
            when '+' { $vm.write_arithmetic("add") }                  # חיבור
            when '-' { $vm.write_arithmetic("sub") }                  # חיסור
            when '*' { $vm.write_call("Math.multiply", 2) }           # כפל – קריאה לפונקציה מובנית
            when '/' { $vm.write_call("Math.divide", 2) }             # חילוק – גם פונקציה
            when '&' { $vm.write_arithmetic("and") }                  # AND לוגי
            when '|' { $vm.write_arithmetic("or") }                   # OR לוגי
            when '<' { $vm.write_arithmetic("lt") }                   # קטן מ־
            when '>' { $vm.write_arithmetic("gt") }                   # גדול מ־
            when '=' { $vm.write_arithmetic("eq") }                   # שווה ל־
            default { die "Unknown operator: $op" }                   # אופרטור לא חוקי
        }
    }
}
# פונקציה שמקמפלת רשימת ביטויים (expressionList) המחוברת בפסיקים
# מחזירה את מספר הביטויים ברשימה
sub compile_expressionList(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm --> Int) {
    my $count = 0;

    # אם הסימן הנוכחי הוא סוגריים סגורים – אין ביטויים ברשימה, מחזירים 0
    return $count if @tokens[$i] eq '<symbol> ) </symbol>';

    # מקמפלים ביטוי ראשון ברשימה
    compile_expression(@tokens, $i, $symbol-table, $vm);
    $count++;

    # לולאה שרצה כל עוד יש פסיקים, ומקמפלת את הביטויים שאחרי כל פסיק
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $i++;  # דילוג על הפסיק
        compile_expression(@tokens, $i, $symbol-table, $vm);
        $count++;
    }

    # מחזירים את מספר הביטויים שזוהו ברשימה
    return $count;
}
# פונקציה שמקמפלת הוראת return ב־Jack
sub compile_return(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # בדיקה שהטוקן הראשון הוא מילת המפתח 'return'
    die "Expected 'return' keyword" unless @tokens[$i++] eq '<keyword> return </keyword>';

    # בדיקה אם אחרי return יש ביטוי להחזרה (כלומר, לא סמי-קולון)
    if @tokens[$i] ne '<symbol> ; </symbol>' {
        compile_expression(@tokens, $i, $symbol-table, $vm);  # קומפילציה של הביטוי להחזרה
        $vm.write_return;  # ביצוע הפקודה return, הערך נמצא על הסטאק
    }
    else {
        # אם אין ביטוי להחזרה, מחזירים כברירת מחדל 0
        $vm.write_push("constant", 0);
        $vm.write_return;
    }

    # בדיקה שפקודת ה־return מסתיימת בסמי-קולון
    die "Expected ';' at end of return" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $i++;  # דילוג על הסמי-קולון
}
# מפרש ומקמפלת פקודת do ב־Jack
sub compile_do(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # לדלג על מילת המפתח 'do'
    $i++;

    # החלק הראשון של השם יכול להיות שם פונקציה, מחלקה, או משתנה
    my $name1 = extract_token_text(@tokens[$i]);
    $i++;

    my $func_name;
    my $n_args = 0;

    # בדיקה אם יש נקודה שמציינת קריאה לפונקציה של אובייקט או סטטית של מחלקה
    if @tokens[$i] eq '<symbol> . </symbol>' {
        $i++;
        my $name2 = extract_token_text(@tokens[$i]);
        $i++;

        # אם name1 הוא משתנה בטבלת הסמלים – זוהי קריאה למתודה על אובייקט
        if $symbol-table.kind_of($name1):exists {
            my $object_type = $symbol-table.type_of($name1);
            $func_name = $object_type ~ "." ~ $name2;
            # דחיפת כתובת האובייקט (this) כארגומנט ראשון
            $vm.write_push($symbol-table.segment_of($name1), $symbol-table.index_of($name1));
            $n_args = 1;
        }
        else {
            # קריאה סטטית למחלקה
            $func_name = $name1 ~ "." ~ $name2;
        }
    }
    else {
        # קריאה למתודה במחלקה הנוכחית
        $func_name = $CURRENT_CLASS ~ "." ~ $name1;
        # דחיפת this (pointer 0) כארגומנט ראשון
        $vm.write_push("pointer", 0);
        $n_args = 1;
    }

    # וידוא שיש סוגר פותח
    die "Expected '(' after subroutine name in do" unless @tokens[$i] eq '<symbol> ( </symbol>';
    $i++;

    # קומפילציה של רשימת הביטויים כארגומנטים לפונקציה
    my $count = compile_expressionList(@tokens, $i, $symbol-table, $vm);
    $n_args += $count;

    # וידוא שיש סוגר סוגר
    die "Expected ')' after expressionList in do" unless @tokens[$i] eq '<symbol> ) </symbol>';
    $i++;

    # וידוא שיש סמי-קולון בסוף הפקודה
    die "Expected ';' after do statement" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $i++;

    # קריאה לפונקציה ב־VM עם מספר הארגומנטים הכולל
    $vm.write_call($func_name, $n_args);

    # פקודת do לא מחזירה ערך, לכן יש לשחרר את הערך המוחזר (אם קיים) באמצעות pop ל-temp 0
    $vm.write_pop("temp", 0);

    return;  # אין יצירת XML לפקודת do
}


# מפרש פקודת while

my $while_counter = 0;  # משתנה גלובלי, צריך להיות מחוץ לפונקציה

sub compile_while(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    my $label_start = "WHILE_EXP" ~ $while_counter;  # תווית לתחילת הלולאה
    my $label_end   = "WHILE_END" ~ $while_counter;  # תווית לסיום הלולאה
    $while_counter++;

    die "Expected 'while' keyword" unless @tokens[$i++] eq '<keyword> while </keyword>';

    die "Expected '(' after while" unless @tokens[$i++] eq '<symbol> ( </symbol>';

    # כתיבת תווית לתחילת הלולאה
    $vm.write_label($label_start);

    # פרשנות תנאי ה־while, התוצאה תישאר על ה־stack
    compile_expression(@tokens, $i, $symbol-table, $vm);

    die "Expected ')' after condition in while" unless @tokens[$i] eq '<symbol> ) </symbol>';

    $i++;  # דילוג על סוגר סגור ')'

    die "Expected opens curly brackets after while condition" unless @tokens[$i] eq '<symbol> { </symbol>';
    $i++;  # דילוג על סוגר מסולסל '{'

    # אם התנאי שקרי, קפוץ לסוף הלולאה
    $vm.write_arithmetic("not");  # הפוך את ערך התנאי (true->false, false->true)
    $vm.write_if($label_end);

    # פרשנות גוף הלולאה
    compile_statements(@tokens, $i, $symbol-table, $vm);

    die "Expected '}' to close while body" unless @tokens[$i] eq '<symbol> } </symbol>';
    $i++;  # דילוג על סוגר מסולסל סגור '}'

    # קפוץ חזרה לתחילת הלולאה לבדיקת התנאי מחדש
    $vm.write_goto($label_start);

    # תווית לסיום הלולאה
    $vm.write_label($label_end);
}

my $if_counter = 0;

sub compile_if(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # יצירת תוויות ייחודיות עבור כל if על מנת למנוע התנגשויות
    my $label_index = $if_counter++;
    my $label_true  = "IF_TRUE$label_index";
    my $label_false = "IF_FALSE$label_index";
    my $label_end   = "IF_END$label_index";

    # בדיקה שהטוקן הנוכחי הוא מילת המפתח 'if'
    unless @tokens[$i++] eq '<keyword> if </keyword>' {
        say "Expected 'if', got {@tokens[$i-1]}";  # הודעת שגיאה דיבוגית אם לא נמצא 'if'
        return;
    }

    # בדיקה שהטוקן הבא הוא סוגר פותח '('
    unless @tokens[$i++] eq '<symbol> ( </symbol>' {
        say "Expected '(', got {@tokens[$i-1]}";  # הודעת שגיאה דיבוגית במקרה של טעות בתחביר
        return;
    }

    # קומפילציה של הביטוי שבין הסוגריים (תנאי ה-if)
    compile_expression(@tokens, $i, $symbol-table, $vm);

    # בדיקה שהטוקן הבא הוא סוגר סוגר ')'
    unless @tokens[$i++] eq '<symbol> ) </symbol>' {
        say "Expected ')', got {@tokens[$i-1]}";  # הודעה במקרה שפספס סוגר סוגר
        return;
    }

    # כתיבת פקודת קפיצה אם התנאי נכון
    $vm.write_if($label_true);

    # קפיצה לתווית false אם התנאי שקרי
    $vm.write_goto($label_false);

    # תווית true - גוף ה-if יורץ כאן
    $vm.write_label($label_true);

    # בדיקה שהטוקן הבא הוא סוגר מסולסל פתוח '{' לפתיחת בלוק הפקודות
    unless @tokens[$i++] eq '<symbol> { </symbol>' {
        say "Expected to pens curly brackets, got {@tokens[$i-1]}";  # שגיאה דיבוגית במידה והבלוק לא נפתח כראוי
        return;
    }

    # קומפילציה של הפקודות שבתוך בלוק ה-if
    compile_statements(@tokens, $i, $symbol-table, $vm);

    # בדיקה שהבלוק נסגר עם סוגר מסולסל סגור '}'
    unless @tokens[$i++] eq '<symbol> } </symbol>' {
        say "Expected '}', got {@tokens[$i-1]}";  # שגיאה במקרה שלא נמצא סוגר מסולסל סגור
        return;
    }

    # טיפול במצב של else (אם יש)
    if @tokens[$i] eq '<keyword> else </keyword>' {
        # קפיצה בסוף ה-if כדי לדלג על ה־else
        $vm.write_goto($label_end);

        # תווית false - גוף ה-else יופעל אם התנאי היה שקרי
        $vm.write_label($label_false);

        $i++;  # דילוג על מילת המפתח 'else'

        # בדיקה שסוגר המסולסל של ה-else נפתח
        unless @tokens[$i++] eq '<symbol> { </symbol>' {
            say "Expected opens curly brackets after else, got {@tokens[$i-1]}";  # הודעה במקרה של טעות בתחביר
            return;
        }

        # קומפילציה של הפקודות בתוך בלוק ה-else
        compile_statements(@tokens, $i, $symbol-table, $vm);

        # וידוא שהבלוק נסגר בסוגר מסולסל סגור '}'
        die "Expected '}' to close else body" unless @tokens[$i] eq '<symbol> } </symbol>';
        $i++;

        # תווית סוף ה-if/else
        $vm.write_label($label_end);
    }
    else {
        # אם אין else, תווית false תכיל את ההמשך הרגיל של התוכנית
        $vm.write_label($label_false);
    }
}



sub compile_let(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    $i++;  # דילוג על מילת המפתח 'let'

    # שליפת שם המשתנה מתוך הטוקן
    my $var_token = @tokens[$i++];
    my $var_name = extract_identifier($var_token);

    my $is_array = False;  # דגל שמציין אם הגישה היא למערך

    # בדיקה האם לאחר שם המשתנה יש גישה למערך (סוגריים מרובעים)
    if @tokens[$i] eq '<symbol> [ </symbol>' {
        $is_array = True;
        $i++;  # דילוג על הסוגר המרובע הפותח '['

        # דחיפת הכתובת הבסיסית של המערך ל־VM (למשל: base address של המשתנה)
        my $kind = $symbol-table.kind_of($var_name);
        my $index = $symbol-table.index_of($var_name);
        $vm.write_push(var_kind_to_segment($kind), $index);

        # קומפילציה של הביטוי שמייצג את האינדקס במערך
        compile_expression(@tokens, $i, $symbol-table, $vm);

        # חיבור האינדקס לכתובת הבסיסית כדי לקבל את הכתובת הסופית
        $vm.write_arithmetic("add");

        # וידוא סגירת סוגר מרובע ']'
        die "Expected ']' in let array assignment" unless @tokens[$i] eq '<symbol> ] </symbol>';
        $i++;  # דילוג על הסוגר המרובע הסוגר ']'
    }

    # וידוא שיש סימן השמה '=' אחרי שם המשתנה או הגישה למערך
    die "Expected '=' in let statement" unless @tokens[$i] eq '<symbol> = </symbol>';
    $i++;  # דילוג על '='

    # קומפילציה של הביטוי המייצג את הערך להצבה
    compile_expression(@tokens, $i, $symbol-table, $vm);

    # דילוג על סמי-קולון ';' שמסיים את פקודת ה-let
    $i++;

    # טיפול במקרה של מערך: כתובת וערך נמצאים על הסטאק, יש להציב את הערך בכתובת
    if $is_array {
        $vm.write_pop('temp', 0);        # שמירת הערך הזמני ב-temp 0
        $vm.write_pop('pointer', 1);     # הגדרת pointer 1 (that) לכתובת היעד
        $vm.write_push('temp', 0);       # החזרת הערך לסטאק
        $vm.write_pop('that', 0);        # הצבת הערך במיקום המדויק בזיכרון
    }
    else {
        # במקרה של משתנה רגיל, פשוט להוציא את הערך למיקום המתאים בסטאק
        my $kind = $symbol-table.kind_of($var_name);
        my $index = $symbol-table.index_of($var_name);
        $vm.write_pop(var_kind_to_segment($kind), $index);
    }
}

# מפרש בלוק של פקודות – let, if, while, do, return
sub compile_statements(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    loop {
        my $token = @tokens[$i];

        if $token eq '<keyword> let </keyword>' {
            compile_let(@tokens, $i, $symbol-table, $vm);
        }
        elsif $token eq '<keyword> if </keyword>' {
            compile_if(@tokens, $i, $symbol-table, $vm);
        }
        elsif $token eq '<keyword> while </keyword>' {
            compile_while(@tokens, $i, $symbol-table, $vm);
        }
        elsif $token eq '<keyword> do </keyword>' {
            compile_do(@tokens, $i, $symbol-table, $vm);
        }
        elsif $token eq '<keyword> return </keyword>' {
            compile_return(@tokens, $i, $symbol-table, $vm);
        }
        else {
            last; # לא פקודה חוקית – עצור
        }
    }
}


#מגדירה משתנים מסוג var בתוך פונקציה (בתוך גוף פונקציה)
sub compile_varDec(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # מילה ראשונה חייבת להיות var
    die "Expected 'var' at start of varDec" unless @tokens[$i] eq '<keyword> var </keyword>';
    $i++;  # var

    # טיפוס משתנה - שולפים את הטקסט הנקי
    my $type_token = @tokens[$i++];
    my $clean_type = extract_token_text($type_token);

    # שם משתנה ראשון
    my $name_token = @tokens[$i++];

    die "Invalid identifier: $name_token"
    unless $name_token.starts-with('<identifier>') && $name_token.ends-with('</identifier>');


    my $name = $name_token.substr(12, $name_token.chars - 12 - 13).trim;

    # הוספה לטבלת הסמלים עם הטיפוס הנקי
    $symbol-table.define($name, $clean_type, 'var');

    # משתנים נוספים מופרדים בפסיקים
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $i++;  # ,

        $name_token = @tokens[$i++];

        die "Invalid identifier: $name_token"
        unless $name_token.starts-with('<identifier>') && $name_token.ends-with('</identifier>');

        $name = $name_token.substr(12, $name_token.chars - 12 - 13).trim;

        $symbol-table.define($name, $clean_type, 'var');
    }

    die "Expected ';' in varDec at token $i" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $i++;  # ;

    # לא מחזירים שום דבר, כי לפי הבקשה לא לצבור XML
}

sub compile_subroutineBody(
        @tokens,
        $i is rw,
        SymbolTable $symbol-table,
        VMwriter $vm,
        Str $subroutine_type,
        Str $subroutine_name
                           ) {
    # ודא שהתחלת גוף תת-הפונקציה היא עם סוגר מסולסל פתוח '{'
    die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
    $i++;  # דילוג על '{'

    # לולאה לטיפול בהכרזות משתנים מסוג var בתחילת גוף התת-פונקציה
    while @tokens[$i] eq '<keyword> var </keyword>' {
        my $prev_i = $i;
        compile_varDec(@tokens, $i, $symbol-table, $vm);
        # וידוא שהלולאה מתקדמת, למנוע לולאה אינסופית
        die "No progress in varDec loop in subroutineBody! i=$i" if $i == $prev_i;
    }

    # כתיבת כותרת הפונקציה ל־VM, הכוללת שם הפונקציה ומספר המשתנים המקומיים
    my $n_locals = $symbol-table.var_count("var");
    $vm.write_function("$CURRENT_CLASS.$subroutine_name", $n_locals);

    say "Compiling $subroutine_type $CURRENT_CLASS.$subroutine_name with $n_locals locals";

    # טיפול מיוחד לפי סוג תת-הפונקציה
    if $subroutine_type eq 'method' {
        # שיטה: העברת 'this' לפרמטר הראשון
        $vm.write_push('argument', 0);
        $vm.write_pop('pointer', 0);
    }
    elsif $subroutine_type eq 'constructor' {
        # בנאי: הקצאת זיכרון למספר השדות (field) במחלקה
        my $n_fields = $symbol-table.var_count('field');
        $vm.write_push('constant', $n_fields);
        $vm.write_call('Memory.alloc', 1);
        $vm.write_pop('pointer', 0);  # הגדרת this למצביע לזיכרון שהוקצה
    }

    # קומפילציה של שאר הפקודות בגוף תת-הפונקציה
    compile_statements(@tokens, $i, $symbol-table, $vm);

    # סיום גוף התת-פונקציה, דילוג על סוגר מסולסל סגור '}'
    #die "Expected '}' at subroutineBody end at token $i" unless @tokens[$i] eq '<symbol> } </symbol>';
    $i++;  # דילוג על '}'
}
sub compile_parameterList(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {

    # פונקציה פנימית לבדיקת האם טוקן הוא טיפוס חוקי לפרמטר: int, boolean, char או מזהה (מחלקה)
    sub is_type(Str $token) {
        return $token.starts-with('<keyword> int </keyword>')
                || $token.starts-with('<keyword> boolean </keyword>')
                || $token.starts-with('<keyword> char </keyword>')
                || ($token.starts-with('<identifier>') && $token.ends-with('</identifier>'));
    }

    # אם הסוגר סוגר מופיע מיד, אין פרמטרים - יוצאים מהפונקציה
    return if @tokens[$i] eq '<symbol> ) </symbol>';

    # קריאת הפרמטר הראשון
    die "Unexpected token for parameter type at $i: " ~ @tokens[$i] unless is_type(@tokens[$i]);
    my $type_token = @tokens[$i++];
    my $clean_type = extract_token_text($type_token);

    die "Expected parameter name at token $i" unless @tokens[$i].starts-with('<identifier>');
    my $name_token = @tokens[$i++];

    # הוצאת שם הפרמטר מתוך הטוקן
    my $name = $name_token ~~ /^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/ ?? ~$0 !! die "Invalid identifier: $name_token";

    # הוספת הפרמטר לטבלת הסמלים כסוג 'argument'
    $symbol-table.define($name, $clean_type, 'argument');

    # טיפול בפרמטרים נוספים, מופרדים בפסיקים
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $i++; # דילוג על הפסיק

        die "Unexpected token for parameter type after comma at $i: " ~ @tokens[$i] unless is_type(@tokens[$i]);
        $type_token = @tokens[$i++];
        $clean_type = extract_token_text($type_token);

        die "Expected parameter name after comma at token $i" unless @tokens[$i].starts-with('<identifier>');
        $name_token = @tokens[$i++];

        # הוצאת שם הפרמטר הנוסף
        $name = $name_token ~~ /^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/ ?? ~$0 !! die "Invalid identifier: $name_token";

        # הוספת הפרמטר לטבלת הסמלים
        $symbol-table.define($name, $clean_type, 'argument');
    }
}

sub compile_subroutine(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # איפוס טבלת הסמלים לרמת תת-הפונקציה (subroutine)
    $symbol-table.start_subroutine;

    # שליפת סוג תת-הפונקציה: constructor / function / method
    my $subroutine_type = extract_token_text(@tokens[$i++]);

    # שליפת סוג החזרה: void / int / שם מחלקה
    my $return_type     = extract_token_text(@tokens[$i++]);

    # שם תת-הפונקציה
    my $subroutine_name = extract_token_text(@tokens[$i++]);

    # וידוא שקיים סוגר פותח '(' אחרי שם הפונקציה
    die "Expected '(' after subroutine name" unless @tokens[$i] eq '<symbol> ( </symbol>';
    $i++;  # דילוג על '('

    # אם זו מתודה, יש להוסיף לפרמטרים את 'this' (המשתנה שמייצג את האובייקט)
    if $subroutine_type eq 'method' {
        $symbol-table.define('this', $CURRENT_CLASS, 'arg');
    }

    # קומפילציה של רשימת הפרמטרים ועדכון טבלת הסמלים
    compile_parameterList(@tokens, $i, $symbol-table, $vm);

    # וידוא שקיים סוגר סוגר ')' אחרי רשימת הפרמטרים
    die "Expected ')' after parameters" unless @tokens[$i] eq '<symbol> ) </symbol>';
    $i++;  # דילוג על ')'

    # קומפילציה של גוף התת-פונקציה
    compile_subroutineBody(@tokens, $i, $symbol-table, $vm, $subroutine_type, $subroutine_name);
}
sub compile_classVarDec(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm) {
    # קריאת המילה הראשונה שמציינת את סוג המשתנה: static או field
    my $kind_token = @tokens[$i++];
    my $kind;
    if $kind_token eq '<keyword> static </keyword>' { $kind = 'static'; }
    elsif $kind_token eq '<keyword> field </keyword>' { $kind = 'field'; }
    else { die "Unexpected class var kind: $kind_token"; }

    # קריאת טיפוס המשתנה: int, boolean, שם מחלקה וכדומה
    my $type_token = @tokens[$i++];
    my $clean_type = extract_token_text($type_token);

    # קריאת שם המשתנה הראשון
    my $name_token = @tokens[$i++];
    my $name = $name_token ~~ /^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/
            ?? ~$0
            !! die "Invalid identifier: $name_token";

    # הוספת המשתנה לטבלת הסמלים ברמת המחלקה
    $symbol-table.define($name, $clean_type, $kind);

    # טיפול במשתנים נוספים שמופיעים אחרי פסיק
    while @tokens[$i] eq '<symbol> , </symbol>' {
        $i++;  # דילוג על הפסיק
        $name_token = @tokens[$i++];
        $name = $name_token ~~ /^ \<identifier\> \s* (.+?) \s* \<\/identifier\> $/
                ?? ~$0
                !! die "Invalid identifier: $name_token";

        # הוספת המשתנים הנוספים לטבלת הסמלים
        $symbol-table.define($name, $clean_type, $kind);
    }

    # וידוא שקיים סמי-קולון ';' בסוף ההכרזה
    die "Expected ';' in classVarDec" unless @tokens[$i] eq '<symbol> ; </symbol>';
    $i++;  # דילוג על הסמי-קולון
}

sub compile_class(@tokens, $i is rw, SymbolTable $symbol-table, VMwriter $vm){

    # ציפייה למילה class
    die q[Expected 'class'] unless @tokens[$i] eq '<keyword> class </keyword>';
    $i++;

    # שם המחלקה
    my $class_name_token = @tokens[$i++];
    my $class_name_text = extract_token_text($class_name_token);
    $symbol-table.define_class_name($class_name_text);
    $CURRENT_CLASS = $class_name_text;

    # פתיחת סוגריים מסולסלים
    die q[Expected '{'] unless @tokens[$i] eq '<symbol> { </symbol>';
    $i++;

    # משתני מחלקה (field/static)
    while @tokens[$i] ~~ /^ '<keyword> ' (static|field) ' </keyword>' / {
        compile_classVarDec(@tokens, $i, $symbol-table, $vm);
    }

    # תתי-שגרה (constructor / function / method)
    while @tokens[$i] eq '<keyword> constructor </keyword>' ||
            @tokens[$i] eq '<keyword> function </keyword>' ||
            @tokens[$i] eq '<keyword> method </keyword>' {
        compile_subroutine(@tokens, $i, $symbol-table, $vm);
    }

    # סיום המחלקה עם }
    die q[Expected '}'] unless @tokens[$i] eq '<symbol> } </symbol>';
    $i++;

}

sub process_file(Str $filepath) {
    say "Processing file: $filepath";

    my @tokens = read_tokens($filepath);
    my $i = 0;

    my $symbol-table = SymbolTable.new;
    my $vm = VMwriter.new;
    say "DEBUG: VMwriter type is ", $vm.WHAT;

    my $result = compile_class(@tokens, $i, $symbol-table, $vm);
    $symbol-table.debug_print();

    # תיקיית הקובץ (לדוגמה: ...\Average)
    my $file-dir = $filepath.IO.parent;

    # שם התיקייה הנוכחית (Average)
    my $dir-name = $file-dir.basename;

    # תיקיית האב (לדוגמה: ...\11)
    my $parent-dir = $file-dir.parent;

    # שם התיקייה החדשה: AverageVM
    my $vm-dir-name = "{$dir-name}VM";

    # נתיב מלא לתיקייה החדשה
    my $output-dir = $parent-dir.child($vm-dir-name);

    # יצירת התיקייה אם לא קיימת
    $output-dir.mkdir unless $output-dir.d;

    # שם הקובץ בלי הסיומת T.xml
    my $base-name = $filepath.IO.basename.subst('T.xml', '');

    # יצירת שם לקובץ ה-VM
    my $vmfile = $output-dir.child("{$base-name}.vm");
    $vmfile.spurt($vm.output);
    say "VM code saved to '$vmfile'";

    # שמירת קובץ טבלת הסמלים באותה תיקייה של הקובץ המקורי
    my $symfile = $file-dir.child("{$dir-name}_{$base-name}.sym.txt");
    $symfile.spurt($symbol-table.Str);
    say "Symbol table saved to '$symfile'";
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

