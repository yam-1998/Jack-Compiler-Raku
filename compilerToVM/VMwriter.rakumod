# מגדיר מחלקה (unit class) בשם VMwriter
unit class VMwriter;

# משתנה פרטי של המחלקה - מערך שורות מסוג Str
has Str @!lines;

# בנאי (constructor) - יוצר מופע חדש של המחלקה
method new {
    self.bless;  # מחזיר מופע חדש עם מערך השורות שהוגדר
}

# כותב פקודת push אל הקובץ (למשל push local 0)
method write_push(Str $segment, Int $index) {
    @!lines.push("push $segment $index");  # מוסיף את השורה למערך
}

# כותב פקודת pop (למשל pop argument 2)
method write_pop(Str $segment, Int $index) {
    @!lines.push("pop $segment $index");
}

# כותב פקודת אריתמטיקה (add, sub, neg וכו')
method write_arithmetic(Str $command) {
    @!lines.push($command);  # שומר את הפקודה כמו שהיא
}

# כותב תווית (label X)
method write_label(Str $label) {
    @!lines.push("label $label");
}

# כותב פקודת goto (מעבר ללא תנאי)
method write_goto(Str $label) {
    @!lines.push("goto $label");
}

# כותב פקודת if-goto (מעבר מותנה)
method write_if(Str $label) {
    @!lines.push("if-goto $label");
}

# כותב פקודת קריאה לפונקציה (call Foo 2)
method write_call(Str $name, Int $nArgs) {
    @!lines.push("call $name $nArgs");
}

# כותב הגדרה של פונקציה (function Bar 3)
method write_function(Str $name, Int $nLocals) {
    @!lines.push("function $name $nLocals");
}

# כותב פקודת return
method write_return {
    @!lines.push("return");
}

# מחזיר את כל השורות שכתבו עד עכשיו כמחרוזת אחת, עם מעבר שורה ביניהן
method output {
    @!lines.join("\n");  # מחבר את כל השורות למחרוזת אחת עם \n בין כל שורה
}

# שומר את הפלט לקובץ (הקובץ יקבל את כל התוכן מהשיטה output)
method save_to_file(Str $filename) {
    $filename.IO.spurt(self.output);  # כותב את התוכן לתוך קובץ בשם הנתון
}
