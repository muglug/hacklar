namespace Lara\Test;

use namespace App\Models;
use namespace HH\Lib\C;
use namespace Lara;

final class ObservedUser extends Models\Users {
  public vec<string> $events = vec[];
  public ?string $veto = null;

  <<__Override>>
  protected async function fireModelEvent(
    string $event,
    bool $halt = true,
  ): Awaitable<bool> {
    $this->events[] = $event;
    return !$halt || $this->veto !== $event;
  }
}

<<__EntryPoint>>
async function model_instance_tests(): Awaitable<void> {
  $db = await (
    \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
      ? \App\connect()
      : \Illuminate\Database\Connectors\SQLiteConnector::connect(':memory:')
  );
  try {
    await $db->execute(Lara\Sql::raw(
      'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
    ));
    await $db->execute(Lara\Sql::raw(
      'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
    ));
    await $db->execute(Lara\Sql::raw(
      'CREATE TEMPORARY TABLE notes (id BIGINT PRIMARY KEY, body TEXT NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
    ));
    $post = await Models\Posts::create($db, shape(
      'id' => 1,
      'user_id' => 1,
      'title' => 'Typed post',
    ));
    $note = await Models\Notes::create($db, shape(
      'id' => 1,
      'body' => 'Typed note',
    ));
    invariant(
      $post->getAttribute(#title) === 'Typed post' &&
        $note->getAttribute(#body) === 'Typed note',
      'Generated instance factories work across model schemas',
    );
    $user = new ObservedUser($db, shape(
      'id' => 1,
      'name' => 'Original',
      'email' => 'model@example.test',
    ));
    $existed = $user->exists;
    $connection = $user->getConnection();
    invariant(
      !$existed &&
        $connection->dialect() === $db->dialect() &&
        $user->isDirty() &&
        $user->getAttribute(#name) === 'Original',
      'New models hold typed attributes before persistence',
    );
    invariant(
      await $user->save() &&
        $user->exists &&
        $user->wasRecentlyCreated &&
        $user->isClean(vec['name', 'email']) &&
        $user->getAttribute(#score) === 0 &&
        $user->getAttribute(#bio) is null &&
        $user->events === vec['saving', 'creating', 'created', 'saved'],
      'Instance save inserts, hydrates defaults and runs the creation lifecycle',
    );
    $user->events = vec[];
    $user->setAttribute(#name, 'Changed')->setAttribute(#bio, null);
    invariant(
      $user->isDirty(vec['name']) &&
        !$user->isDirty(vec['bio', 'score']) &&
        $user->getDirty() === dict['name' => 'Changed'],
      'Typed setters track changed values and ignore equivalent values',
    );
    await $db->execute(
      Lara\Sql::raw('UPDATE users SET score = 17 WHERE id = 1'),
    );
    invariant(
      await $user->save() &&
        $user->isClean() &&
        $user->wasChanged(vec['name']) &&
        !$user->wasChanged(vec['score']) &&
        $user->getChanges() === dict['name' => 'Changed'] &&
        $user->events === vec['saving', 'updating', 'updated', 'saved'],
      'Saving writes dirty fields and records the last update',
    );
    $loaded = (await Models\Users::find($db, 1)) as nonnull;
    invariant(
      $loaded->getAttribute(#score) === 17 &&
        $loaded->getAttribute(#name) === 'Changed' &&
        !$loaded->wasRecentlyCreated &&
        $loaded->isClean(),
      'find returns an attached model and unrelated database changes survive save',
    );
    $user->setAttribute(#name, 'Unsaved');
    $fresh = (await $user->fresh()) as nonnull;
    invariant(
      $fresh->getAttribute(#name) === 'Changed' &&
        $user->getAttribute(#name) === 'Unsaved' &&
        $user->isDirty(),
      'fresh returns another model without changing the current instance',
    );
    $refreshed = await $user->refresh();
    invariant(
      $refreshed->getAttribute(#name) === 'Changed' &&
        $user->getAttribute(#score) === 17 &&
        $user->isClean(),
      'refresh replaces current attributes and synchronizes the original values',
    );
    $user->events = vec[];
    invariant(
      await $user->save() && $user->events === vec['saving', 'saved'],
      'A clean save skips updating and updated events',
    );
    invariant(
      await $user->update(shape('name' => 'Updated')) &&
        $user->getAttribute(#name) === 'Updated',
      'Instance update fills typed attributes and saves',
    );
    $user->setAttribute(#id, 2);
    invariant(await $user->save(), 'Changing a primary key can be saved');
    $oldKey = await Models\Users::find($db, 1);
    $newKey = await Models\Users::find($db, 2);
    invariant(
      $oldKey is null && $newKey is nonnull,
      'Updates locate the row using its original primary key',
    );
    $user->events = vec[];
    $user->veto = 'updating';
    $user->setAttribute(#name, 'Vetoed');
    $saved = await $user->save();
    $persisted = (await Models\Users::find($db, 2)) as nonnull;
    invariant(
      !$saved &&
        $user->isDirty() &&
        $user->events === vec['saving', 'updating'] &&
        $persisted->getAttribute(#name) === 'Updated',
      'A veto leaves pending attributes dirty and does not write',
    );
    $user->veto = null;
    await $user->refresh();
    $other = await Models\Users::create($db, shape(
      'id' => 3,
      'name' => 'Factory',
      'email' => 'factory@example.test',
    ));
    invariant(
      $other->exists && $other->getAttribute(#name) === 'Factory',
      'create returns a persistent model instance',
    );
    $models = await Models\Users::query($db)->orderBy(#id)->getModels();
    invariant(
      C\count($models) === 2 && $models[0]->getAttribute(#id) === 2,
      'getModels hydrates independent attached instances',
    );
    $unsaved = new Models\Users($db, shape(
      'id' => 4,
      'name' => 'Pending',
      'email' => 'pending@example.test',
    ));
    $updated = await $unsaved->update(shape('name' => 'Ignored'));
    $deleted = await $unsaved->delete();
    invariant(
      !$updated &&
        $unsaved->getAttribute(#name) === 'Pending' &&
        $deleted is null,
      'Updating or deleting an unsaved model does not write',
    );
    $user->events = vec[];
    $deleted = await $user->delete();
    $missing = await Models\Users::find($db, 2);
    invariant(
      $deleted === true &&
        !$user->exists &&
        $user->events === vec['deleting', 'deleted'] &&
        $missing is null,
      'Instance delete runs its lifecycle and marks the model as absent',
    );
    if ($db->dialect() === Lara\Dialect::SQLITE) {
      $replica = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
      );
      try {
        await $replica->execute(Lara\Sql::raw(
          'CREATE TABLE users (id BIGINT PRIMARY KEY, name TEXT, email TEXT, bio TEXT, score INTEGER)',
        ));
        $connections = new Lara\ReadWriteConnection($db, $replica, false);
        $written = await Models\Users::create($connections, shape(
          'id' => 5,
          'name' => 'Primary',
          'email' => 'primary@example.test',
        ));
        $lagging = await Models\Users::find($connections, 5);
        $current = await $written->fresh();
        invariant(
          $written->getAttribute(#score) === 0 &&
            $lagging is null &&
            $current is nonnull &&
            $current->getAttribute(#name) === 'Primary',
          'Insert hydration and fresh use the primary even when replica reads are not sticky',
        );
      } finally {
        await $replica->close();
      }
    }
    \printf(
      "Attached model instances passed with %s\n",
      (string)$db->dialect(),
    );
  } finally {
    await $db->close();
  }
}
