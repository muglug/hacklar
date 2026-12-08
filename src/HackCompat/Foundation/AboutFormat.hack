namespace HackCompat\Foundation;

/**
 * The formatter AboutCommand::format() returns: Laravel returns a closure
 * that takes whether the output is JSON; Hack cannot tell such a closure
 * apart from other detail values, so it is wrapped. Call resolve with
 * true for JSON output and false for the console.
 */
final class AboutFormat {
    public function __construct(public (function(bool): mixed) $resolve) {}
}
