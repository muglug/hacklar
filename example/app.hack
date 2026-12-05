namespace App;

use namespace Lara;
use namespace App\Models;

function migrations(): vec<Lara\Migration> {
  return vec[
    shape(
      'id' => '001_create_users',
      'statements' => vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS users (
      id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL,
      email VARCHAR(255) NOT NULL UNIQUE, bio TEXT, score INTEGER NOT NULL DEFAULT 0
    )',
      )],
    ),
    shape(
      'id' => '002_create_posts',
      'statements' => vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS posts (
      id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL,
      rating DOUBLE, FOREIGN KEY (user_id) REFERENCES users(id)
    )',
      )],
    ),
  ];
}

function setting(string $name, string $fallback): string {
  $value = \getenv($name);
  return $value is string ? $value : $fallback;
}

async function connect(): Awaitable<Lara\Database> {
  $driver = setting('DB_CONNECTION', 'sqlite');
  if ($driver === 'mysql') {
    return await Lara\MysqlDriver::connect(
      setting('DB_HOST', '127.0.0.1'),
      (int)setting('DB_PORT', '3306'),
      setting('DB_DATABASE', 'larahack'),
      setting('DB_USERNAME', ''),
      setting('DB_PASSWORD', ''),
    );
  }
  invariant($driver === 'sqlite', 'Unknown DB_CONNECTION %s', $driver);
  return await Lara\SqliteDriver::connect(
    setting('DB_DATABASE', __DIR__.'/app.sqlite'),
    setting('HHVM_BIN', 'hhvm'),
  );
}

final class CreateUser extends Lara\FormRequest<Models\UsersInsert> {
  public function validate(Lara\Request $request): Models\UsersInsert {
    $data = $request->jsonObject();
    $id = $data['id'] ?? null;
    $name = $data['name'] ?? null;
    $email = $data['email'] ?? null;
    if (
      !($id is int) ||
      $id < 1 ||
      !($name is string) ||
      \trim($name) === '' ||
      \strlen($name) > 120 ||
      !($email is string) ||
      \strlen($email) > 255 ||
      \filter_var($email, \FILTER_VALIDATE_EMAIL) === false
    ) {
      throw new Lara\HttpError(422, 'Expected a positive integer id, name and valid email');
    }
    return shape('id' => $id, 'name' => $name, 'email' => $email);
  }
}

function application(Lara\Database $db): Lara\Application {
  return Lara\Application::configure()->withServices($services ==> {
    $services->singleton<Lara\Database>($_ ==> $db);
  })
    ->withRouting(($routes, $services) ==> {
      $db = $services->get<Lara\Database>();
      $routes->get('/up', async $_ ==> Lara\Response::json(shape('status' => 'ok')));
      $routes->get('/users', async $_ ==> {
        $rows = await Models\Users::query($db)->orderBy(#id)->limit(100)->getSummary();
        return Lara\Response::json($rows);
      });
      $routes->getModel(
        '/users/{id}',
        $id ==> Models\Users::find($db, $id),
        async ($_, $user) ==> Lara\Response::json($user),
      );
      $routes->postForm('/users', new CreateUser(), async ($_, $data) ==> {
        $row = await $db->transaction(async $tx ==> {
          await Models\Users::insert($tx, $data);
          return await Models\Users::find($tx, $data['id']);
        });
        return Lara\Response::json($row, 201);
      });
    })
    ->withMiddleware(async ($request, $next) ==> {
      $response = await $next($request);
      $response->headers['X-Content-Type-Options'] = 'nosniff';
      return $response;
    });
}
