namespace HackCompat\Database;

// The part of a stored date or time that a date-based where compares.
enum DatePart: string {
    Date = 'date';
    Time = 'time';
    Day = 'day';
    Month = 'month';
    Year = 'year';
}
