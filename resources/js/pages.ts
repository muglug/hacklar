import Directory from './pages/Directory';
import Profile from './pages/Profile';
import ErrorPage from './pages/Error';

export function resolve(name: string) {
  switch (name) {
    case 'Directory': return Directory;
    case 'Profile': return Profile;
    case 'Error': return ErrorPage;
    default: throw new Error('Unknown page: ' + name);
  }
}
