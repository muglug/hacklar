namespace Illuminate\Queue\Jobs;

/**
 * Parses and resolves job names. A Hack job is a registered handler name;
 * names of the Laravel form Class@method still parse.
 */
abstract final class JobName {
    // Parse the given job name into a class / method array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function parse(string $job): (string, ?string) {
        return \Illuminate\Support\Str::parseCallback($job, 'fire');
    }

    // Get the resolved name of the queued job class.
    public static function resolve(
        string $name,
        dict<string, mixed> $payload,
    ): string {
        $display = $payload['displayName'] ?? null;
        if ($display is string && $display !== '') return $display;
        return $name;
    }

    // Get the class name for queued job class.
    public static function resolveClassName(
        string $name,
        dict<string, mixed> $payload,
    ): string {
        $data = $payload['data'] ?? null;
        if ($data is KeyedContainer<_, _>) {
            $command = $data['commandName'] ?? null;
            if ($command is string) return $command;
        }
        return $name;
    }
}
