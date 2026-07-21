platform :ios, '18.0'
use_frameworks!

target 'AnimeAlbum' do
  pod 'onnxruntime-objc', '~> 1.23'
  pod 'ObjectBox', '~> 5.1'
  pod 'JXPhotoBrowser', '~> 4.1'

  target 'AnimeAlbumTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |configuration|
      configuration.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
    end
  end
end
