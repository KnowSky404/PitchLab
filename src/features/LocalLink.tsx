import { Link } from "react-router";
import { local } from "../i18n/localResults";

export function LocalLink() {
  return (
    <Link className="text-link min-h-11" to="/comparisons">
      {local.title} →
    </Link>
  );
}
