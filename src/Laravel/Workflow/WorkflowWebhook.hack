namespace Laravel\Workflow;

use namespace HH\Lib\Str;
final class WorkflowWebhook {
    const string ROUTE = 'workflow.token.webhook';
    const string PATH = '/workflow/webhook/{id}';
    const int MAX_BYTES = 1048576;

    public static function url(
        \Illuminate\Foundation\Application $app,
        string $run,
        string $token,
        int $expires,
    ): string {
        invariant(
            $run !== '' && $token !== '' && $expires > 0,
            'Invalid workflow callback',
        );
        return $app->signedRoute(
            self::ROUTE,
            dict['id' => $run],
            $expires,
            dict['token' => $token],
        );
    }

    public static async function accept(
        \Illuminate\Http\Request $request,
        \Illuminate\Routing\UrlGenerator $signed,
        \Hacklar\JobQueue $jobs,
    ): Awaitable<\Laravel\Workflow\WorkflowTokenResume> {
        if ($request->method !== (string)\Hacklar\Method::POST)
            throw new \Hacklar\HttpError(
                405,
                'Method not allowed',
                dict['Allow' => 'POST'],
            );
        $signed->verify($request);
        $run = $request->route()?->originalParameter('id') ?? '';
        $token = ($request->query('token') |> $$ is string ? $$ : '');
        if ($run === '' || $token === '')
            throw new \Hacklar\HttpError(403, 'Invalid workflow callback');

        $reader = $request->bodyStream();
        $body = await $reader->readAllAsync(self::MAX_BYTES + 1);
        if (Str\length($body) > self::MAX_BYTES)
            throw new \Hacklar\HttpError(413, 'Workflow callback is too large');
        try {
            \Laravel\Workflow\WorkflowJson::decode($body);
        } catch (\InvalidArgumentException $_) {
            throw new \Hacklar\HttpError(400, 'Expected a JSON body');
        }
        return await $jobs->resumeWorkflow($token, $body, null, $run);
    }
}
