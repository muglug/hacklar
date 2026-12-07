namespace Laravel\Search;

enum SearchAttributeType: string as string {
    TEXT = 'string';
    INTEGER = 'int';
    DECIMAL = 'float';
    BOOLEAN = 'bool';
}
