{{flutter_js}}
{{flutter_build_config}}

// Flutter's entry file keeps its name between builds: the version query makes the browser fetch the new one
// instead of the copy it cached for hours.
const version = {{flutter_service_worker_version}};
_flutter.buildConfig.builds.forEach(function (build) {
  if (build.mainJsPath) build.mainJsPath += "?v=" + version;
});

_flutter.loader.load({
  serviceWorkerSettings: {
    serviceWorkerVersion: version,
  },
});
