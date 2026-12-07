namespace Laravel\Search;

enum SearchOperator: string as string {
    EQ = '=';
    NE = '!=';
    LT = '<';
    LE = '<=';
    GT = '>';
    GE = '>=';
    IN = 'IN';
    NOT_IN = 'NOT IN';
}
