class ApplicationController < ActionController::Base
  include Authentication
  # Rails' :modern set, with a newer Firefox: the menu needs popover (125) and Tailwind 4 needs 128
  allow_browser versions: { safari: 17.2, chrome: 120, firefox: 128, opera: 106, ie: false }

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Or Back could show private pages, or a typed password, after signing out. On every page, because
  # Turbo loads private ones into a document that may have started as a public one.
  before_action :no_store
end
