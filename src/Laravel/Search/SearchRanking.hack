namespace Laravel\Search;

enum SearchRanking: string as string {
    TEXT = 'text';
    SEMANTIC = 'semantic';
    HYBRID = 'hybrid';
}
