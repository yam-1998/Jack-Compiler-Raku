# הגדרת מחלקה בשם SymbolTable
unit class SymbolTable;
# טבלת הסמלים לרמת מחלקה (class-level)
# המשתנה הוא Hash (מילון), מפתח הוא שם המשתנה, והערך הוא Hash נוסף עם סוג, קטגוריה, ואינדקס
#%. זהו Hash חשוף אוטומטית
has %.class-scope;
# טבלת הסמלים לרמת תת-שגרה (subroutine-level)
has %.subroutine-scope;

# מונה לכל סוג של משתנה: static, field (ב-class), argument, var (ב-subroutine)
# מבנה של Hash רגיל (שלא נגיש אוטומטית כמו .class-scope), שמחזיק מונה לכל סוג
has %!indexes = (
static   => 0,
field    => 0,
argument => 0,
var      => 0,
);
# טבלה לשמות של מחלקות שהוגדרו
# Hash שבו המפתחות הם שמות מחלקות והערכים הם True
has %!class-names;  # שמות מחלקות
#התחלה מחדש של טבלת הסמלים עבור תת-שגרה חדשה:
# מוחק את כל משתני ה-subroutine ומאפס את המונים הרלוונטיים
method start_subroutine {
    %.subroutine-scope = ();            # איפוס טבלת משתני תת-שגרה
    %!indexes<argument> = 0;            # איפוס מונה arguments
    %!indexes<var> = 0;                 # איפוס מונה var
}
#שמירת שם מחלקה והבדיקה אם שם מסוים הוא שם מחלקה:
method define_class_name(Str $name) {
    %!class-names{$name} = True;         # מוסיף את שם המחלקה לרשימה
}

method is_class_name(Str $name) {
    return %!class-names{$name}:exists;  # בודק אם השם קיים ברשימת שמות המחלקות
}
# הגדרת משתנה חדש: מוסיף רשומה עם שם, סוג, קטגוריה ואינדקס לטבלה המתאימה
method define(Str $name, Str $type, Str $kind is copy) {
    $kind = 'argument' if $kind eq 'arg';  # תיקון עבור arg שמגיע מהקוד או מה-XML
    my $index = %!indexes{$kind}++;      # לוקח את האינדקס המתאים ומעלה אותו באחד
    my %entry = (                        # יוצר רשומה עם פרטי המשתנה
    type  => $type,
    kind  => $kind,
    index => $index,
    );

    # מוסיף את המשתנה לטבלת המחלקה או תת-שגרה לפי הסוג שלו
    if $kind eq 'static' || $kind eq 'field' {
        %.class-scope{$name} = %entry;
    }
    elsif $kind eq 'argument' || $kind eq 'var' {
        %.subroutine-scope{$name} = %entry;
    }
    else {
        die "Unknown kind: $kind";       # טיפול בשגיאה אם הקטגוריה לא מוכרת
    }
}

# מחזיר את מספר המשתנים שהוגדרו עבור kind מסוים (כגון var)
method var_count(Str $kind) {
    return %!indexes{$kind};
}
# החלק הבא מכיל פונקציות לשליפת פרטים על משתנים לפי שמם:
# מחזיר את הקטגוריה של משתנה: static / field / argument / var
# בודק קודם בטבלת תת-שגרה ואח"כ בטבלת המחלקה
method kind_of(Str $name) {
    return %.subroutine-scope{$name}<kind> // %.class-scope{$name}<kind> // Nil;
}

# מחזיר את טיפוס המשתנה (int, boolean וכו')
method type_of(Str $name) {
    return %.subroutine-scope{$name}<type> // %.class-scope{$name}<type> // Nil;
}

# מחזיר את האינדקס של המשתנה (unique per kind)
method index_of(Str $name) {
    return %.subroutine-scope{$name}<index> // %.class-scope{$name}<index> // Nil;
}

# מחזיר true/false אם המשתנה קיים בטבלה כלשהי
method has(Str $name) {
    return defined %.subroutine-scope{$name} || defined %.class-scope{$name};
}

# הפונקציה הזו מדפיסה את כל תוכן טבלת הסמלים באופן מפורט ונוח לקריאה
method debug_print() {
    say "=== SYMBOL TABLE DEBUG PRINT ===";

    say "\n--- Class Scope Variables ---";
    if %.class-scope.elems == 0 {
        say "(אין משתנים ב-class scope)";
    }
    else {
        for %.class-scope.kv -> $name, %entry {
            say "Name: $name";
            say "  Type : " ~ %entry<type>;
            say "  Kind : " ~ %entry<kind>;
            say "  Index: " ~ %entry<index>;
        }
    }

    say "\n--- Subroutine Scope Variables ---";
    if %.subroutine-scope.elems == 0 {
        say "(there is no subroutine scope)";
    }
    else {
        for %.subroutine-scope.kv -> $name, %entry {
            say "Name: $name";
            say "  Type : " ~ %entry<type>;
            say "  Kind : " ~ %entry<kind>;
            say "  Index: " ~ %entry<index>;
        }
    }

    say "\n--- Defined Class Names ---";
    if %!class-names.keys.elems == 0 {
        say "(אין שמות מחלקות מוגדרים)";
    }
    else {
        for %!class-names.keys -> $class_name {
            say "Class Name: $class_name";
        }
    }

    say "=== END OF SYMBOL TABLE ===\n";
}

#שיטה שמחזירה את הטבלה כמחרוזת (לשימוש פנימי או הדפסה פשוטה):
method Str {
    my $str = "=== Class Scope ===\n";
    for %.class-scope.kv -> $name, %entry {
        $str ~= "$name: type=$%entry<type>, kind=$%entry<kind>, index=$%entry<index>\n";
    }

    $str ~= "=== Subroutine Scope ===\n";
    for %.subroutine-scope.kv -> $name, %entry {
        $str ~= "$name: type=$%entry<type>, kind=$%entry<kind>, index=$%entry<index>\n";
    }

    $str ~= "=== Class Names ===\n";
    for %!class-names.keys -> $class_name {
        $str ~= "$class_name\n";
    }

    return $str;
}
# המרה של שם משתנה ל"segment" ב-VM (כגון local, argument, this וכו')
method segment_of(Str $name --> Str) {
    if self.subroutine-scope{$name}:exists {
        my $kind = self.subroutine-scope{$name}<kind>;
        return $kind eq 'var'        ?? 'local'
        !! $kind eq 'argument'  ?? 'argument'
        !! $kind;
    }
    elsif self.class-scope{$name}:exists {
        my $kind = self.class-scope{$name}<kind>;
        return $kind eq 'field' ?? 'this'
        !! $kind eq 'static' ?? 'static'
        !! $kind;
    }
    else {
        die "segment_of: variable '$name' not found in symbol table";
    }
}
