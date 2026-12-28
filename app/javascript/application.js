// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

// The UMD build registers every chart type and exposes window.Chart, which Chartkick uses
import "chart.js"

import "chartkick"

// Turbo forgets its cached pages after a form answered with HTML, but not after a stream
Turbo.StreamActions.clear_cache = () => Turbo.cache.clear()