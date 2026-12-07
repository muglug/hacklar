namespace HackCompat\Database;

// Laravel's index hint type strings: use, force or ignore.
enum IndexHintType: string {
    USE = 'hint';
    FORCE = 'force';
    IGNORE = 'ignore';
}
