Pod::Spec.new do |s|
  s.name             = 'adkit_ks'
  s.version          = '0.2.2'
  s.summary          = 'Kuaishou Alliance rewarded video adapter for AdKit.'
  s.description      = <<-DESC
Kuaishou Alliance (KSAdSDK) rewarded video adapter for the AdKit mediation core.
                       DESC
  s.homepage         = 'https://github.com/matrix-ai-labs/adkit'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'Matrix AI Labs'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.resource_bundles = { 'adkit_ks_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.dependency 'KSAdSDK', '~> 5.10.20.1'
  s.platform         = :ios, '13.0'
  s.static_framework = true

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }
  s.swift_version = '5.0'
end
