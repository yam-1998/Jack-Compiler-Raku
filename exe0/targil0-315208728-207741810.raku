#!/usr/bin/env raku
#Orly Sellem 315208728
#Miriam Fridman 207741810
#Nurit Grinberg - 44 group
use v6.d;

our $total_buy = 0;
our $total_cell = 0;

sub HandleBuy( Str $product_name, Int $amount, Num $price, $fh) {
    # הדפסת פרטי הקנייה
    $fh.say("### BUY $product_name ###");
    $fh.say($amount * $price);
    $total_buy += $amount * $price;
}

sub HandleCell(Str $product_name, Int $amount, Num $price, $fh) {
    # כתיבת הנתונים לפלט
    $fh.say("\$\$\$ CELL $product_name \$\$\$");
    $fh.say($amount * $price);
    $$total_cell += $amount * $price;
}

sub MAIN(Str $path = "C:\\Users\\osell\\CommaProjects\\targil0") {
    # יצירת אובייקט של IO::Path
    my $path_obj = $path.IO;

    # בדוק אם זה תיקייה
    die "The path is not a valid directory!" unless $path_obj.d;

    my $folder_name = $path_obj.basename;
    my $output_file = "$path/$folder_name.asm";  # בניית שם קובץ הפלט עם הנתיב המלא

    # פתיחת קובץ הפלט לכתיבה
    my $fh = open $output_file, :w or die "Could not open output file for writing.";

    # מעבר על כל קבצי ה-VM בתיקייה
    for $path_obj.dir.grep({ $_.basename.ends-with(".vm") }) -> $file {
        my $file_name = $file.basename;  # קובץ נוכחי
        my $name_without_extension = $file_name.substr(0, $file_name.chars - 3);  # הסרת הסיומת .vm

        # כתיבת שם הקובץ ללא הסיומת לקובץ הפלט
        $fh.say($name_without_extension);

        # קריאת הקובץ שורה-אחר-שורה
        for $file.IO.lines -> $line {
            my @words = $line.split(' ');  # פיצול השורה למילים, אני בודק פיצול לפי רווחים

            if @words[0] eq "buy" {
                HandleBuy(@words[1], @words[2].Int, @words[3].Num, $fh);
            }
            elsif @words[0] eq "cell" {
                HandleCell(@words[1], @words[2].Int, @words[3].Num, $fh);
            }
        }

    }

    $fh.say("TOTAL BUY: $total_buy");
    $fh.say("TOTAL CELL: $total_cell");

    # סגירת הקובץ
    $fh.close;
}
