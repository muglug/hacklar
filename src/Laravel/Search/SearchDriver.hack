namespace Laravel\Search;

enum SearchDriver: string {
    MEILI = 'meilisearch';
    TYPESENSE = 'typesense';
    TURBOPUFFER = 'turbopuffer';
}
