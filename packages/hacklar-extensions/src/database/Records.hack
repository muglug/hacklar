namespace Lara;
case type RecordConnection = \Illuminate\Database\Connection
    | \Lara\Transaction
    | \Lara\ReadWriteConnection;

enum RecordEvent: string {
    CREATED = 'created';
    UPDATED = 'updated';
    DELETED = 'deleted';
}
