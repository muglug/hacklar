namespace Hacklar;
case type RecordConnection = \Illuminate\Database\Connection
    | \Hacklar\Transaction
    | \Hacklar\ReadWriteConnection;

enum RecordEvent: string {
    CREATED = 'created';
    UPDATED = 'updated';
    DELETED = 'deleted';
}
