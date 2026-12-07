namespace Laravel\Inertia;

enum PropMerge: string as string {
    APPEND = 'mergeProps';
    PREPEND = 'prependProps';
    DEEP = 'deepMergeProps';
}
