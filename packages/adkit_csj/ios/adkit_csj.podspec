Pod::Spec.new do |s|
  s.name             = 'adkit_csj'
  s.version          = '0.2.6'
  s.summary          = 'ByteDance CSJ China and GroMore mediation rewarded video adapter for AdKit.'
  s.description      = <<-DESC
ByteDance CSJ China (Ads-CN / BUAdSDK + CSJMediation-Only) rewarded video adapter for the AdKit mediation core.
                       DESC
  s.homepage         = 'https://github.com/matrix-ai-labs/adkit'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'Matrix AI Labs'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.resource_bundles = { 'adkit_csj_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.dependency 'Ads-CN/BUAdSDK', '~> 7.9.0.5'
  s.dependency 'Ads-CN/CSJMediation-Only', '~> 7.9.0.5'
  s.platform         = :ios, '13.0'
  s.static_framework = true

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }
  s.swift_version = '5.0'
end
