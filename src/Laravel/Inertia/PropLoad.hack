namespace Laravel\Inertia;

enum PropLoad: string {
    LAZY = 'lazy';
    ALWAYS = 'always';
    OPTIONAL = 'optional';
    DEFERRED = 'deferred';
}
