# Search

Declare text columns in a table's `searchable` list in the model configuration and run `bin/models`. The generated query's `search($terms)` matches every whitespace-separated term against the selected columns. It binds the terms and treats LIKE wildcards as literal text. The people directory at `/app` uses this query by default. Search reads the same rows as the rest of the query, including pending changes inside a transaction.

Set `SEARCH_ENGINE=hybrid` to combine text and embedding results using weighted reciprocal ranks. Supply `text_weight`, `semantic_weight`, or `min_similarity` as search options.

To use an external directory index, set `SEARCH_ENGINE` to `meilisearch`, `typesense`, or `turbopuffer`. Configure the matching endpoint and credentials in [the search configuration](../example/search.hack). Set `SEARCH_PREFIX` to isolate applications that share a backend. Run `search:import` to configure the index and load existing users. The directory indexes name and bio, then fetches matching SQL rows in search rank order. Record observers enqueue index updates for the worker. Set `SEARCH_QUEUE=0` to index after commit in the caller. Run the import after bulk SQL inserts or updates that bypass observers. For a clean rebuild after bulk deletions, run `search:flush` before `search:import`. Use `search:delete-index` to remove the configured directory index.

Set `SEARCH_RANKING=semantic` or `hybrid` to enable vector search on an external engine. For application-generated vectors, configure `SEARCH_EMBEDDING_DIMENSIONS`, `SEARCH_EMBEDDING_URL`, and `SEARCH_EMBEDDING_MODEL`, with `SEARCH_EMBEDDING_KEY` if the endpoint requires it. For provider-generated vectors, configure the embedder for Meilisearch, Typesense, or Turbopuffer in the search configuration. Rebuild the index before changing vector dimensions. Use `RemoteSearchIndex::raw` for provider response metadata and facets.

Declare typed remote attributes as filterable or sortable and index their values with `RemoteSearchIndex::putRecord`. Pass `SearchConstraints` to `search`, `raw`, or `simplePaginate`. The paginator hydrates hits in rank order and returns the page data and a `has_more` flag. Supported filters and sorting depend on the engine and ranking mode.

For semantic directory search, set `SEARCH_ENGINE=semantic`, `SEARCH_EMBEDDING_URL` to an OpenAI-compatible embeddings endpoint, and `SEARCH_EMBEDDING_MODEL` to its model name. Supply `SEARCH_EMBEDDING_KEY` when the endpoint requires authentication. Run migrations and `search:import` to populate the SQL vector store before querying it. The `discard` engine returns an empty result set.

[Back to the documentation index](README.md)
