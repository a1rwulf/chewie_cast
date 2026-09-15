Pod::Spec.new do |s|
  s.name             = 'chewie_cast'
  s.version          = '0.1.0'
  s.summary          = 'Cast backends for Chewie: Google Cast and AirPlay.'
  s.description      = <<-DESC
Native support for Chewie's casting API. Provides AirPlay route selection and
route-change reporting on iOS; Google Cast is handled through
flutter_chrome_cast.
                       DESC
  s.homepage         = 'https://github.com/a1rwulf/chewie_cast'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Wolfgang Haupt' => 'haupt.wolfgang@gmail.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'chewie_cast/Sources/chewie_cast/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
